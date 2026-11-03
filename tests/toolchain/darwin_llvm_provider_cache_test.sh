#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?compiler path required}; stdlib=${2:?frozen standard library required}
case "$(uname -s):$(uname -m)" in Darwin:arm64) ;; *) exit 0 ;; esac
tmp=$(mktemp -d /tmp/meh-llvm-provider-cache.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'LLVM provider cache artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
limit=$(command -v gtimeout || command -v timeout)
fail() { cat "$tmp/build.log" >&2; printf '%s\n' "$*" >&2; exit 1; }
find "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" "$root/tests/toolchain/fixtures/darwin_driver_plan/check_value.go" >> "$tmp/frozen.sha256"
CGO_ENABLED=0 "$limit" -k 5 60 go build -o "$tmp/check" "$root/tests/toolchain/fixtures/darwin_driver_plan/check_value.go"
mkdir "$tmp/providers with spaces" "$tmp/source"
cat > "$tmp/selected linker" <<'LINK'
#!/bin/sh
printf '%s\n' selected >> "$MEH_LINKER_CALLS"
exec /usr/bin/ld "$@"
LINK
chmod +x "$tmp/selected linker"
export MEH_LINKER_CALLS="$tmp/linker-calls" MEH_BACKEND=llvm MEH_CACHE_DIR="$tmp/cache"
for kind in exe dylib; do
 constructor=Binary; body='fn main() int64 { ret fixtureValue() }'; output="$tmp/app"
 if [ "$kind" = dylib ]; then constructor=SharedLibrary; body='fn Value() int64 { ret fixtureValue() }'; output="$tmp/libprobe.dylib"; fi
 printf 'extern fn fixtureValue() int64\n%s\n' "$body" > "$tmp/source/main.meh"
 cat > "$tmp/source/mehkfile" <<MEH
@inc mehk
fn targets()
{
 p = mehk.Project("local/llvm-provider-cache")
 target = p.$constructor("probe")
 target.Source("main.meh")
 target.LinkFlags("dryrun", "-###")
 target.LinkFlags("release", "'$tmp/providers with spaces/value.o'")
 mehk.AddProject(p)
}
MEH
 for value in 17 23; do
  printf '.text\n.globl _fixtureValue\n_fixtureValue:\n mov x0, #%s\n ret\n' "$value" > "$tmp/provider.s"
  /usr/bin/as -arch arm64 -mmacosx-version-min=15.0 "$tmp/provider.s" -o "$tmp/providers with spaces/value.o"
  for pass in cold warm; do
   "$limit" -k 5 60 "$compiler" build "$tmp/source" --stdlib "$stdlib" --runtime none --static-runtime --static-stdlib --strip never --linker "$tmp/selected linker" -o "$output" > "$tmp/build.log" 2>&1 || fail 'LLVM provider build failed'
   if [ "$pass" = warm ]; then
    grep -Fq "BUILD $output: up to date (cached)" "$tmp/build.log" || fail 'unchanged LLVM provider did not hit cache'
    shasum -a 256 -c "$tmp/entry.sha256" > "$tmp/entry-check.log" || fail 'warm LLVM cache entry changed'
    find "$tmp/cache" -name '*.entry' -type f -exec stat -f '%N %i %m %c %z' {} + | sort > "$tmp/entry-after.stat"
    cmp "$tmp/entry.stat" "$tmp/entry-after.stat" || fail 'warm LLVM cache entry was rewritten'
    [ "$(wc -l < "$tmp/linker-calls")" = "$calls" ] || fail 'warm cache executed selected linker'
   else
    if grep -Fq 'up to date (cached)' "$tmp/build.log"; then fail 'changed LLVM object reused previous output'; fi
    find "$tmp/cache" -name '*.entry' -type f -exec shasum -a 256 {} + > "$tmp/entry.sha256"
    find "$tmp/cache" -name '*.entry' -type f -exec stat -f '%N %i %m %c %z' {} + | sort > "$tmp/entry.stat"
    calls=$(wc -l < "$tmp/linker-calls")
   fi
   "$tmp/check" "$output" "$value"
   if [ "$kind" = exe ]; then actual=0; "$output" || actual=$?; [ "$actual" = "$value" ] || fail 'executable returned stale value'; fi
  done
 done
 if [ "$kind" = exe ]; then
  shasum -a 256 "$output" > "$tmp/previous-output.sha256"
  cp "$tmp/selected linker" "$tmp/linker.saved"
  printf '#!/bin/sh\nprintf "deliberate selected linker failure\n" >&2\nexit 71\n' > "$tmp/selected linker"
  if "$limit" -k 5 60 "$compiler" build "$tmp/source" --stdlib "$stdlib" --runtime none --static-runtime --static-stdlib --strip never --linker "$tmp/selected linker" -o "$output" > "$tmp/build.log" 2>&1; then fail 'selected linker failure silently fell back'; fi
  grep -Fq 'deliberate selected linker failure' "$tmp/build.log" || fail 'selected linker diagnostic was lost'
  shasum -a 256 -c "$tmp/previous-output.sha256" > "$tmp/output-check.log" || fail 'failed link damaged previous output'
  shasum -a 256 -c "$tmp/entry.sha256" > "$tmp/entry-check.log" || fail 'failed link damaged previous cache entry'
  cp "$tmp/linker.saved" "$tmp/selected linker"
  "$limit" -k 5 60 "$compiler" build "$tmp/source" --stdlib "$stdlib" --runtime none --static-runtime --static-stdlib --strip never --linker "$tmp/selected linker" -o "$output" > "$tmp/build.log" 2>&1 || fail 'restored selected linker failed'
  grep -Fq 'up to date (cached)' "$tmp/build.log" || fail 'restored selected linker did not recover previous cache entry'
  if "$limit" -k 5 60 "$compiler" build "$tmp/source" --stdlib "$stdlib" --runtime none --static-runtime --static-stdlib --strip never --linker "$tmp/selected linker" --profile dryrun -o "$tmp/dryrun" > "$tmp/build.log" 2>&1; then fail 'driver dry run was executed as a real link'; fi
  [ ! -e "$tmp/dryrun" ] || fail 'driver dry run unexpectedly produced an output'
 fi
 printf 'LLVM provider cache: %s object replacement and warm reuse passed\n' "$kind"
done
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
