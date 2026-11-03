#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?fresh compiler required}; stdlib=${2:?frozen standard library required}
case "$(uname -s):$(uname -m)" in Darwin:arm64) ;; *) exit 0 ;; esac
temporary_root=${TMPDIR:-"$root/.bench-work"}; mkdir -p "$temporary_root"
work=$(mktemp -d "$temporary_root/meh-tool-execution-cache.XXXXXX")
cleanup() {
	status=$?
	if [ "$status" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$work"; else printf 'Tool execution cache artefacts: %s\n' "$work" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$work/source" "$work/tools with spaces"
printf 'fn main() int64 { ret 17 }\n' > "$work/source/main.meh"
real_linker=$(/usr/bin/xcrun --find ld)
tool="$work/tools with spaces/arbitrary executable name"
ln -s "$real_linker" "$tool"
limit=$(command -v gtimeout || command -v timeout)
export MEH_CACHE_DIR="$work/cache" MEH_BACKEND=
unset MEH_LEAK MEH_BACKEND_OBJECT_ONLY
build() {
	CC=/__unused_cc_missing__ CXX=/__unused_cxx_missing__ "$limit" -k 5 90 "$compiler" build "$work/source" --stdlib "$stdlib" --runtime none --static-stdlib --strip never --linker "$tool" -o "$work/program" "$@"
}
expect_program() { status=0; "$work/program" || status=$?; [ "$status" = 17 ]; }
find "$work/source" "$stdlib" -type f -exec shasum -a 256 {} + > "$work/frozen.sha256"
shasum -a 256 "$compiler" >> "$work/frozen.sha256"
for pass in cold warm; do
	build > "$work/$pass.log" 2>&1 || { cat "$work/$pass.log" >&2; exit 1; }
	expect_program
	if [ "$pass" = warm ]; then grep -Fq "BUILD $work/program: up to date (cached)" "$work/$pass.log"; fi
done
find "$work/cache" -name program.entry -type f > "$work/entries"
[ "$(wc -l < "$work/entries" | tr -d ' ')" = 1 ]
while IFS= read -r entry; do shasum -a 256 "$entry"; stat -f '%N %i %m %c %z' "$entry" > "$work/entry.stat"; done < "$work/entries" > "$work/entry.sha256"
shasum -a 256 "$work/program" > "$work/program.sha256"
rm "$tool"; ln -s /usr/bin/false "$tool"
if build > "$work/failed.log" 2>&1; then printf 'failed selected tool unexpectedly succeeded\n' >&2; exit 1; fi
shasum -a 256 -c "$work/entry.sha256" > "$work/failed-entry.verify.log"
shasum -a 256 -c "$work/program.sha256" > "$work/failed-program.verify.log"
rm "$tool"; ln -s "$work/missing tool" "$tool"
if build > "$work/missing.log" 2>&1; then printf 'missing selected tool unexpectedly succeeded\n' >&2; exit 1; fi
rm "$tool"; ln -s "$real_linker" "$tool"
build > "$work/recovery.log" 2>&1 || { cat "$work/recovery.log" >&2; exit 1; }
grep -Fq "BUILD $work/program: up to date (cached)" "$work/recovery.log"
while IFS= read -r entry; do stat -f '%N %i %m %c %z' "$entry"; done < "$work/entries" > "$work/entry-after.stat"
cmp "$work/entry.stat" "$work/entry-after.stat"
shasum -a 256 -c "$work/entry.sha256" > "$work/recovery-entry.verify.log"
# Opaque wrappers remain valid selections, but cannot attest their interpreter
# and delegated commands. Each invocation must run without reusing an image.
rm "$tool"
cat > "$tool" <<'SH'
#!/bin/sh
printf 'invoked\n' >> "$MEH_TOOL_EXECUTION_CALLS"
exec "$MEH_TOOL_EXECUTION_LINKER" "$@"
SH
chmod +x "$tool"
export MEH_TOOL_EXECUTION_CALLS="$work/calls" MEH_TOOL_EXECUTION_LINKER="$real_linker"
for pass in first second; do
	build > "$work/wrapper-$pass.log" 2>&1 || { cat "$work/wrapper-$pass.log" >&2; exit 1; }
	expect_program
	if grep -Fq "BUILD $work/program: up to date (cached)" "$work/wrapper-$pass.log"; then printf 'opaque wrapper reused an unattested image\n' >&2; exit 1; fi
done
[ "$(wc -l < "$work/calls" | tr -d ' ')" = 2 ]
shasum -a 256 -c "$work/entry.sha256" > "$work/wrapper-entry.verify.log"
# Opaque native producers still execute with their private libraries. Their
# runtime protocol is not established by CLI compatibility, so they run uncached.
mkdir "$work/private tooling"
sdk=$(/usr/bin/xcrun --sdk macosx --show-sdk-path)
for name in main failure; do
	/usr/bin/as -arch arm64 -mmacosx-version-min=15.0 "$root/tests/toolchain/fixtures/tool_dependencies/$name.s" -o "$work/private tooling/$name.o"
done
cp "$work/program" "$work/private tooling/reference-image"
ruby - "$root/tests/toolchain/fixtures/tool_dependencies/copy_image.s" "$work/private tooling/linker.s" "$work/private tooling/reference-image" <<'RUBY'
source = File.read(ARGV[0])
path = ARGV[2].bytes.map { |byte| format('\\%03o', byte) }.join
File.write(ARGV[1], source + "\n.cstring\nLimage:\n.asciz \"#{path}\"\n")
RUBY
/usr/bin/as -arch arm64 -mmacosx-version-min=15.0 "$work/private tooling/linker.s" -o "$work/private tooling/provider-a.o"
for generation in a b; do
	object="$work/private tooling/provider-a.o"; [ "$generation" = a ] || object="$work/private tooling/failure.o"
	"$real_linker" -dylib -arch arm64 -platform_version macos 15.0 15.0 -syslibroot "$sdk" -lSystem -install_name "$work/private tooling/libprovider.dylib" "$object" -o "$work/private tooling/provider-$generation.dylib"
done
cp "$work/private tooling/provider-a.dylib" "$work/private tooling/libprovider.dylib"
tool="$work/private tooling/linker"
"$real_linker" -arch arm64 -platform_version macos 15.0 15.0 -syslibroot "$sdk" -lSystem "$work/private tooling/main.o" "$work/private tooling/libprovider.dylib" -o "$tool"
shasum -a 256 "$tool" "$work/private tooling/provider-a.dylib" "$work/private tooling/provider-b.dylib" > "$work/private-fixtures.sha256"
shasum -a 256 "$work/private tooling/reference-image" >> "$work/private-fixtures.sha256"
for pass in cold warm; do
	build > "$work/private-$pass.log" 2>&1 || { cat "$work/private-$pass.log" >&2; exit 1; }
	expect_program
	if grep -Fq "BUILD $work/program: up to date (cached)" "$work/private-$pass.log"; then printf 'opaque native producer reused an image\n' >&2; exit 1; fi
done
find "$work/cache" -name program.entry -type f > "$work/private-entries"
[ "$(wc -l < "$work/private-entries" | tr -d ' ')" = 1 ]
while IFS= read -r entry; do shasum -a 256 "$entry"; done < "$work/private-entries" > "$work/private-entry.sha256"
shasum -a 256 "$work/program" > "$work/private-program.sha256"
cp "$work/private tooling/provider-b.dylib" "$work/private tooling/libprovider.dylib"
status=0; "$tool" -v > "$work/private-reference.log" 2>&1 || status=$?
[ "$status" = 23 ]
if build > "$work/private-changed.log" 2>&1; then printf 'changed tool-only library reused a successful image\n' >&2; exit 1; fi
grep -Fq 'direct backend link failed' "$work/private-changed.log"
shasum -a 256 -c "$work/private-entry.sha256" > "$work/private-failed-entry.verify.log"
shasum -a 256 -c "$work/private-program.sha256" > "$work/private-failed-program.verify.log"
cp "$work/private tooling/provider-a.dylib" "$work/private tooling/libprovider.dylib"
build > "$work/private-recovery.log" 2>&1 || { cat "$work/private-recovery.log" >&2; exit 1; }
if grep -Fq "BUILD $work/program: up to date (cached)" "$work/private-recovery.log"; then printf 'opaque native recovery reused an image\n' >&2; exit 1; fi
shasum -a 256 -c "$work/private-fixtures.sha256" > "$work/private-fixtures.verify.log"
shasum -a 256 -c "$work/private-entry.sha256" > "$work/private-recovery-entry.verify.log"
# A native wrapper which executes another tool has no reusable provenance for
# that delegate. Detect the transition before publication, including a later
# replacement of only the delegate while the selected image stays unchanged.
ln -s "$real_linker" "$work/private tooling/delegate target"
ruby - "$root/tests/toolchain/fixtures/tool_dependencies/linker.s" "$work/private tooling/delegate.s" "$work/private tooling/delegate target" <<'RUBY'
path = ARGV[2].bytes.map { |byte| format('\\%03o', byte) }.join
File.write(ARGV[1], File.read(ARGV[0]) + "\n.cstring\nLlinker:\n.asciz \"#{path}\"\n")
RUBY
/usr/bin/as -arch arm64 -mmacosx-version-min=15.0 "$work/private tooling/delegate.s" -o "$work/private tooling/delegate.o"
"$real_linker" -arch arm64 -platform_version macos 15.0 15.0 -syslibroot "$sdk" -lSystem "$work/private tooling/main.o" "$work/private tooling/delegate.o" -o "$work/private tooling/delegator"
tool="$work/private tooling/delegator"
shasum -a 256 "$tool" > "$work/delegate-fixtures.sha256"
for pass in first second; do
	build > "$work/delegate-$pass.log" 2>&1 || { cat "$work/delegate-$pass.log" >&2; exit 1; }
	expect_program
	if grep -Fq "BUILD $work/program: up to date (cached)" "$work/delegate-$pass.log"; then printf 'native delegate reused an unattested image\n' >&2; exit 1; fi
done
shasum -a 256 "$work/program" > "$work/delegate-program.sha256"
rm "$work/private tooling/delegate target"; ln -s /usr/bin/false "$work/private tooling/delegate target"
status=0; "$tool" -v > "$work/delegate-reference.log" 2>&1 || status=$?
[ "$status" = 1 ]
if build > "$work/delegate-changed.log" 2>&1; then printf 'changed native delegate reused a successful image\n' >&2; exit 1; fi
grep -Fq 'direct backend link failed' "$work/delegate-changed.log"
expect_program
shasum -a 256 -c "$work/delegate-program.sha256" > "$work/delegate-failed-program.verify.log"
shasum -a 256 -c "$work/delegate-fixtures.sha256" > "$work/delegate-fixtures.verify.log"
shasum -a 256 -c "$work/private-entry.sha256" > "$work/delegate-entry.verify.log"
# Reproduce a library loaded and unloaded during execution, outside Mach-O's
# declared graph. Changing only that provider must never restore an earlier hit.
ruby - "$root/tests/toolchain/fixtures/tool_dependencies/dynamic_linker.s" "$work/private tooling/dynamic.s" "$work/private tooling/libprovider.dylib" <<'RUBY'
path = ARGV[2].bytes.map { |byte| format('\\%03o', byte) }.join
File.write(ARGV[1], File.read(ARGV[0]) + "\nLlibrary:\n.asciz \"#{path}\"\n")
RUBY
/usr/bin/as -arch arm64 -mmacosx-version-min=15.0 "$work/private tooling/dynamic.s" -o "$work/private tooling/dynamic.o"
tool="$work/private tooling/dynamic linker"
"$real_linker" -arch arm64 -platform_version macos 15.0 15.0 -syslibroot "$sdk" -lSystem "$work/private tooling/dynamic.o" -o "$tool"
cp "$work/private tooling/provider-a.dylib" "$work/private tooling/libprovider.dylib"
shasum -a 256 "$tool" > "$work/dynamic-fixtures.sha256"
for pass in first second; do
	build > "$work/dynamic-$pass.log" 2>&1 || { cat "$work/dynamic-$pass.log" >&2; exit 1; }
	expect_program
	if grep -Fq "BUILD $work/program: up to date (cached)" "$work/dynamic-$pass.log"; then printf 'opaque dynamic producer reused an image\n' >&2; exit 1; fi
done
shasum -a 256 "$work/program" > "$work/dynamic-program.sha256"
cp "$work/private tooling/provider-b.dylib" "$work/private tooling/libprovider.dylib"
status=0; "$tool" -v > "$work/dynamic-reference.log" 2>&1 || status=$?
[ "$status" = 23 ]
if build > "$work/dynamic-changed.log" 2>&1; then printf 'changed dynamic provider reused a successful image\n' >&2; exit 1; fi
grep -Fq 'direct backend link failed' "$work/dynamic-changed.log"
shasum -a 256 -c "$work/dynamic-program.sha256" > "$work/dynamic-failed-program.verify.log"
shasum -a 256 -c "$work/dynamic-fixtures.sha256" > "$work/dynamic-fixtures.verify.log"
shasum -a 256 -c "$work/private-entry.sha256" > "$work/dynamic-entry.verify.log"
shasum -a 256 -c "$work/frozen.sha256" > "$work/frozen.verify.log"
printf 'ok native tool cache: warm reuse, executable/library replacement, missing selection, recovery and script/native delegation\n'
