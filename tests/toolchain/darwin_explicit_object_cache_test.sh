#!/bin/sh
set -eu
case "$(uname -s):$(uname -m)" in Darwin:arm64) ;; *) exit 0 ;; esac
compiler=${1:?compiler required}; stdlib=${2:?frozen standard library required}
tmp=$(mktemp -d /tmp/meh-explicit-object.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Explicit object artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
limit=$(command -v gtimeout || command -v timeout)
dwarfdump=$(/usr/bin/xcrun --find dwarfdump)
mkdir "$tmp/source" "$tmp/providers with spaces"
for generation in before after; do
 value=17; stamp=202001020304.05
 if [ "$generation" = after ]; then value=23; stamp=202101020304.05; fi
 printf '.text\n.globl _fixtureValue\n_fixtureValue: mov x0, #%s\n ret\n' "$value" > "$tmp/$generation.s"
 /usr/bin/as -arch arm64 -g -mmacosx-version-min=15.0 "$tmp/$generation.s" -o "$tmp/$generation.o"
 touch -t "$stamp" "$tmp/$generation.o"
done
object="$tmp/providers with spaces/current.o"
printf 'extern fn fixtureValue() int64\nfn main() int64 { ret fixtureValue() }\n' > "$tmp/source/main.meh"
cat > "$tmp/source/mehkfile" <<MEH
@inc mehk
fn targets()
{
 p = mehk.Project("local/explicit-object")
 b = p.Binary("probe")
 b.Source("main.meh")
 b.LinkFlags("release", "'$object'")
 mehk.AddProject(p)
}
MEH
cat > "$tmp/selected linker" <<'LINK'
#!/bin/sh
for argument; do
 if [ "$argument" = -o ]; then
  printf '%s\n' "$@" > "$MEH_OBJECT_ARGUMENTS"
  /bin/cp -p "$MEH_OBJECT_REPLACEMENT" "$MEH_OBJECT_PATH"
  break
 fi
done
exec "${MEH_OBJECT_LINKER:-/usr/bin/ld}" "$@"
LINK
chmod +x "$tmp/selected linker"
export MEH_OBJECT_PATH="$object" MEH_OBJECT_REPLACEMENT="$tmp/after.o" MEH_OBJECT_ARGUMENTS="$tmp/arguments"
find "$tmp/source" "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" >> "$tmp/frozen.sha256"
unset MEH_LEAK
expected_time=$(printf '%016x' "$(stat -f %m "$tmp/before.o")")
for mode in release debug; do
 passes='cold warm'; debug_options=
 if [ "$mode" = debug ]; then passes=cold; debug_options='--debug-info --opt debug'; fi
 for backend in ${MEH_EXPLICIT_OBJECT_BACKENDS:-native llvm}; do
  selection=; [ "$backend" = native ] || selection=llvm
  cp -p "$tmp/before.o" "$object"
  output="$tmp/$backend-$mode"
  for pass in $passes; do
   MEH_BACKEND="$selection" MEH_CACHE_DIR="$tmp/cache-$backend-$mode" "$limit" -k 5 90 "$compiler" build "$tmp/source" --stdlib "$stdlib" --runtime none --static-runtime --static-stdlib --profile release --strip never $debug_options --linker "$tmp/selected linker" -o "$output" > "$tmp/$backend-$mode-$pass.log" 2>&1 || { cat "$tmp/$backend-$mode-$pass.log" >&2; exit 1; }
   actual=0; "$limit" -k 2 10 "$output" || actual=$?
   [ "$actual" = 17 ] || { printf '%s/%s/%s consumed replacement object: returned %s, expected 17\n' "$backend" "$mode" "$pass" "$actual" >&2; exit 1; }
   /usr/bin/codesign --verify --strict "$output" > "$tmp/signature.log" 2>&1
   /usr/bin/nm -ap "$output" > "$tmp/symbols"
   grep -F " OSO $object" "$tmp/symbols" | grep -Eq "^$expected_time .* OSO "
   if [ "$mode" = debug ]; then
    "$dwarfdump" --verify "$output.dSYM" > "$tmp/$backend.verify" 2>&1 || { cat "$tmp/$backend.verify" >&2; exit 1; }
    "$dwarfdump" --debug-line "$output.dSYM" > "$tmp/$backend.lines"
    grep -Fq 'before.s' "$tmp/$backend.lines"
    "$dwarfdump" --uuid "$output" > "$tmp/image.uuid"
    "$dwarfdump" --uuid "$output.dSYM" > "$tmp/debug.uuid"
    [ -n "$(awk '{print $2}' "$tmp/image.uuid")" ] && [ "$(awk '{print $2}' "$tmp/image.uuid")" = "$(awk '{print $2}' "$tmp/debug.uuid")" ]
    continue
   fi
   if [ "$pass" = cold ]; then
    cmp "$object" "$tmp/after.o"
    cp -p "$tmp/before.o" "$object"
    "$limit" -k 2 20 /usr/bin/dsymutil "$output" -o "$output.late.dSYM" > "$tmp/$backend-late.log" 2>&1 || { cat "$tmp/$backend-late.log" >&2; exit 1; }
    "$dwarfdump" --debug-line "$output.late.dSYM" > "$tmp/$backend-late.lines"
    grep -Fq 'before.s' "$tmp/$backend-late.lines"
    rm "$tmp/arguments"
    find "$tmp/cache-$backend-$mode" -name '*.entry' -type f -exec shasum -a 256 {} + > "$tmp/cache.sha256"
   else
    grep -Fq "BUILD $output: up to date (cached)" "$tmp/$backend-$mode-$pass.log"
    [ ! -e "$tmp/arguments" ]
    shasum -a 256 -c "$tmp/cache.sha256" > "$tmp/cache.verify.log"
   fi
  done
  printf 'Explicit objects: %s/%s captured bytes, logical debug map and signature passed\n' "$backend" "$mode"
 done
done
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
