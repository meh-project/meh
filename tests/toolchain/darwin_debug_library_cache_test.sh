#!/bin/sh
set -eu
case "$(uname -s):$(uname -m)" in Darwin:arm64) ;; *) exit 0 ;; esac
compiler=${1:?compiler required}; stdlib=${2:?frozen standard library required}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-debug-library.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Debug library artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
limit=$(command -v gtimeout || command -v timeout)
dwarfdump=$(/usr/bin/xcrun --find dwarfdump)
mkdir "$tmp/source"
cat > "$tmp/source/mehkfile" <<'MEH'
@inc mehk
fn targets()
{
 p = mehk.Project("local/debug-cache")
 l = p.SharedLibrary("sample")
 l.Source("sample.meh")
 mehk.AddProject(p)
}
MEH
cat > "$tmp/source/sample.meh" <<'MEH'
@mod sample
fn Value(input:int64) int64
{
 value = input + 17
 ret value
}
MEH
find "$stdlib" "$tmp/source" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" >> "$tmp/frozen.sha256"
unset MEH_LEAK
for backend in ${MEH_DEBUG_LIBRARY_BACKENDS:-external native}; do
 linker=mld
 if [ "$backend" = external ]; then linker=/usr/bin/ld; fi
 output="$tmp/libsample-$backend.dylib"
 bundle="$output.dSYM"
 if [ "$backend" = external ]; then
  # A rejected companion destination must preserve the previous public files.
  printf 'previous image\n' > "$output"
  printf 'previous header\n' > "$tmp/sample-$backend.h"
  printf 'blocked bundle\n' > "$bundle"
  if MEH_CACHE_DIR="$tmp/cache-$backend" "$limit" -k 5 90 "$compiler" build "$tmp/source" --stdlib "$stdlib" --runtime none --static-runtime --static-stdlib --linker "$linker" --debug-info --opt debug --strip never --force -o "$output" > "$tmp/$backend-blocked.log" 2>&1; then
   printf 'debug publication accepted a non-directory companion\n' >&2; exit 1
  fi
  grep -Fq 'debug bundle destination is not a directory' "$tmp/$backend-blocked.log" || { cat "$tmp/$backend-blocked.log" >&2; exit 1; }
  [ "$(cat "$output")" = 'previous image' ]
  [ "$(cat "$tmp/sample-$backend.h")" = 'previous header' ]
  [ "$(cat "$bundle")" = 'blocked bundle' ]
  rm "$output" "$tmp/sample-$backend.h" "$bundle"
 fi
 for pass in cold missing warm; do
  if [ "$pass" = missing ]; then rm -rf "$bundle"; fi
  MEH_CACHE_DIR="$tmp/cache-$backend" "$limit" -k 5 90 "$compiler" build "$tmp/source" --stdlib "$stdlib" --runtime none --static-runtime --static-stdlib --linker "$linker" --debug-info --opt debug --strip never -o "$output" > "$tmp/$backend-$pass.log" 2>&1 || { cat "$tmp/$backend-$pass.log" >&2; exit 1; }
  [ -d "$bundle" ] || { cat "$tmp/$backend-$pass.log" >&2; printf '%s shared debug build produced no dSYM\n' "$backend" >&2; exit 1; }
  [ -f "$bundle/Contents/Resources/DWARF/$(basename "$output")" ] || { printf 'debug member does not match public image basename\n' >&2; exit 1; }
  "$limit" -k 2 15 "$dwarfdump" --verify "$bundle" > "$tmp/$backend-$pass.verify" 2>&1 || { cat "$tmp/$backend-$pass.verify" >&2; exit 1; }
  "$dwarfdump" --uuid "$output" > "$tmp/image.uuid"
  "$dwarfdump" --uuid "$bundle" > "$tmp/debug.uuid"
  image_uuid=$(awk '{print $2}' "$tmp/image.uuid")
  debug_uuid=$(awk '{print $2}' "$tmp/debug.uuid")
  [ -n "$image_uuid" ] && [ "$image_uuid" = "$debug_uuid" ] || { printf 'image/debug UUID mismatch\n' >&2; exit 1; }
  "$dwarfdump" --debug-line "$bundle" > "$tmp/$backend-$pass.lines"
  grep -Fq 'sample.meh' "$tmp/$backend-$pass.lines"
  if [ "$pass" != warm ] && grep -Fq "BUILD $output: up to date (cached)" "$tmp/$backend-$pass.log"; then
   printf 'build reused a debug image with a missing companion\n' >&2; exit 1
  fi
  if [ "$pass" = warm ] && [ "$backend" = native ]; then
   grep -Fq "BUILD $output: up to date (cached)" "$tmp/$backend-$pass.log" || { cat "$tmp/$backend-$pass.log" >&2; exit 1; }
  fi
 done
 printf 'Debug library cache policy: %s dSYM generation/recreation/UUID controls passed\n' "$backend"
done
# External-linker executable workspaces must also retain the public DWARF member name.
cat > "$tmp/program.meh" <<'MEH'
@mod main
fn main() {}
MEH
shasum -a 256 "$tmp/program.meh" >> "$tmp/frozen.sha256"
output="$tmp/debug-executable"
for pass in cold missing; do
 if [ "$pass" = missing ]; then rm -rf "$output.dSYM"; fi
 MEH_CACHE_DIR="$tmp/cache-executable" "$limit" -k 5 90 "$compiler" build "$tmp/program.meh" --stdlib "$stdlib" --runtime none --static-runtime --static-stdlib --linker /usr/bin/ld --debug-info --opt debug --strip never -o "$output" > "$tmp/executable-$pass.log" 2>&1 || { cat "$tmp/executable-$pass.log" >&2; exit 1; }
 [ -f "$output.dSYM/Contents/Resources/DWARF/$(basename "$output")" ] || { printf 'executable debug member has a private workspace basename\n' >&2; exit 1; }
 "$dwarfdump" --uuid "$output" > "$tmp/executable-image.uuid"
 "$dwarfdump" --uuid "$output.dSYM" > "$tmp/executable-debug.uuid"
 [ "$(awk '{print $2}' "$tmp/executable-image.uuid")" = "$(awk '{print $2}' "$tmp/executable-debug.uuid")" ]
 "$limit" -k 2 15 "$dwarfdump" --verify "$output.dSYM" > "$tmp/executable-$pass.verify" 2>&1 || { cat "$tmp/executable-$pass.verify" >&2; exit 1; }
 "$limit" -k 2 10 "$output"
done
printf 'External-linker executable debug basename/recreation/UUID controls passed\n'
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
