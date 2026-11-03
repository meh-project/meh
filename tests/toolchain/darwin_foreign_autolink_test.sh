#!/bin/sh
set -eu
case "$(uname -s):$(uname -m)" in Darwin:arm64) ;; *) exit 0 ;; esac
compiler=${1:?fresh compiler required}
stdlib=${2:?frozen standard library required}
work=$(mktemp -d /tmp/meh-foreign-search.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$work"; else printf 'Foreign auto-link artefacts: %s\n' "$work" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$work/providers" "$work/source"
for value in 17 23; do
 printf '.text\n.globl _fixtureValue\n_fixtureValue: mov x0, #%s\n ret\n' "$value" > "$work/value-$value.s"
 /usr/bin/as -arch arm64 -mmacosx-version-min=15.0 "$work/value-$value.s" -o "$work/value-$value.o"
 /usr/bin/ar -rcs "$work/value-$value.a" "$work/value-$value.o"
done
printf '.text\n.globl _bridge\n_bridge: b _fixtureValue\n.linker_option "-lfixture"\n' > "$work/source/bridge.s"
printf '.text\n.globl _main\n_main: b _bridge\n' > "$work/reference.s"
/usr/bin/as -arch arm64 -mmacosx-version-min=15.0 "$work/reference.s" -o "$work/reference.o"
/usr/bin/as -arch arm64 -mmacosx-version-min=15.0 "$work/source/bridge.s" -o "$work/bridge.o"
cp "$work/value-17.a" "$work/providers/libfixture.a"
sdk=$(/usr/bin/xcrun --sdk macosx --show-sdk-path)
/usr/bin/ld -arch arm64 -platform_version macos 15.0 15.0 -syslibroot "$sdk" -lSystem -L "$work/providers" "$work/reference.o" "$work/bridge.o" -o "$work/reference"
status=0; "$work/reference" || status=$?
[ "$status" = 17 ] || exit 2
printf 'Independent Apple linker auto-link reference returned 17\n'
cat > "$work/source/main.meh" <<'MEH'
@asm darwin/arm64 "bridge.s"
extern fn bridge() int64
fn main() int64 { ret bridge() }
MEH
cat > "$work/source/mehkfile" <<MEH
@inc mehk
fn targets()
{
 p = mehk.Project("local/foreign-search")
 b = p.Binary("probe")
 b.Source("main.meh")
 b.LinkFlags("release", "-L '$work/providers'")
 mehk.AddProject(p)
}
MEH
limit=$(command -v gtimeout || command -v timeout)
find "$work/source" "$stdlib" -type f -exec shasum -a 256 {} + > "$work/frozen.sha256"
shasum -a 256 "$compiler" "$work/value-17.a" "$work/value-23.a" >> "$work/frozen.sha256"
unset MEH_LEAK
for backend in native llvm; do
 selection=; [ "$backend" = native ] || selection=llvm
 output="$work/program-$backend"
 for pass in cold warm; do
  expected=17; [ "$pass" = cold ] || expected=23
  cp "$work/value-$expected.a" "$work/providers/libfixture.a"
  # Restore/rebuild the same output key without single-file overwrite policy.
  rm -f "$output"
  MEH_BACKEND="$selection" CC=/__meh_unused_cc_missing__ CXX=/__meh_unused_cxx_missing__ MEH_CACHE_DIR="$work/cache-$backend" "$limit" -k 5 90 "$compiler" build "$work/source" --stdlib "$stdlib" --runtime none --static-runtime --static-stdlib --strip never --linker /usr/bin/ld -o "$output" > "$work/$backend-$pass.log" 2>&1 || { cat "$work/$backend-$pass.log" >&2; exit 1; }
  status=0; "$output" || status=$?
  [ "$status" = "$expected" ] || { printf "foreign auto-link returned %s, expected %s\n" "$status" "$expected" >&2; exit 1; }
  if grep -Fq "BUILD $output: up to date (cached)" "$work/$backend-$pass.log"; then printf "foreign auto-link policy unexpectedly reused an image cache\n" >&2; exit 1; fi
  : > "$work/image-entries"
  if [ -d "$work/cache-$backend" ]; then
   find "$work/cache-$backend" -name "program-$backend.entry" -type f > "$work/image-entries"
  fi
  [ ! -s "$work/image-entries" ] || { printf "foreign auto-link published an incomplete provider identity\n" >&2; exit 1; }
 done
 printf "Foreign assembly auto-link: %s consumes replaced archives and bypasses image reuse\n" "$backend"
done
shasum -a 256 -c "$work/frozen.sha256" > "$work/frozen.verify.log"
