#!/usr/bin/env bash
set -euo pipefail

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?fresh compiler path required}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
stdlib="$root/stdlib"
case "$(uname -s):$(uname -m)" in Darwin:arm64) ;; *) exit 0 ;; esac

tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-darwin-mld-inprocess.XXXXXX")
cleanup() {
	status=$?
	if (( status == 0 )); then rm -rf "$tmp"; else printf 'Darwin mld in-process artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT HUP INT TERM

fail() {
	echo "darwin_mld_inprocess_test: $*" >&2
	exit 1
}

run() {
	if ! "$@" > "$tmp/command.log" 2>&1; then
		cat "$tmp/command.log" >&2
		fail "command failed: $*"
	fi
}

mkdir -p "$tmp/source" "$tmp/library" "$tmp/out with spaces" "$tmp/fakebin" "$tmp/tool paths"
cat > "$tmp/source/main.meh" <<'EOF'
fn main() int64 { ret 0 }
EOF
cat > "$tmp/library/mehkfile" <<EOF
@inc mehk
fn targets()
{
	project = mehk.Project("example.com/mld-inprocess")
	target = project.SharedLibrary("probe")
	target.Source("main.meh")
	target.LinkFlags("release", "'$tmp/weak-provider.dylib'")
	mehk.AddProject(project)
}
EOF
cat > "$tmp/library/main.meh" <<'EOF'
@mod probe
@asm darwin/arm64 "override.s"
extern fn privateWeakValue() int64
extern fn autoHiddenWeakValue() int64
fn Value() int64 { ret privateWeakValue() + autoHiddenWeakValue() - 23 }
EOF
cat > "$tmp/library/override.s" <<'ASM'
.data
.p2align 3
.globl _weak_override_value
_weak_override_value: .quad 42
.text
.p2align 2
.globl _privateWeakValue
.private_extern _privateWeakValue
.weak_definition _privateWeakValue
_privateWeakValue: mov w0, #13
 ret
.globl _autoHiddenWeakValue
.weak_def_can_be_hidden _autoHiddenWeakValue
_autoHiddenWeakValue: mov w0, #17
 ret
.subsections_via_symbols
ASM
cat > "$tmp/weak-provider.s" <<'ASM'
.data
.p2align 3
.globl _weak_override_value, _provider_override_pointer
.weak_definition _weak_override_value
_weak_override_value: .quad 17
_provider_override_pointer: .quad _weak_override_value
.subsections_via_symbols
ASM
run /usr/bin/clang -target arm64-apple-macos15 -c "$tmp/weak-provider.s" -o "$tmp/weak-provider.o"
run /usr/bin/clang -target arm64-apple-macos15 -dynamiclib "$tmp/weak-provider.o" \
	-Wl,-no_fixup_chains -Wl,-install_name,"$tmp/weak-provider.dylib" -o "$tmp/weak-provider.dylib"

sdk=$(/usr/bin/xcrun --sdk macosx --show-sdk-path)
export MEH_CACHE_DIR="$tmp/cache"
export MEH_MLD_FORBIDDEN_LOG="$tmp/fake-mld.log"
cat > "$tmp/fakebin/mld" <<'SH'
#!/bin/sh
printf 'external mld was invoked\n' >> "$MEH_MLD_FORBIDDEN_LOG"
exit 99
SH
chmod +x "$tmp/fakebin/mld"
path_with_fake_mld="$tmp/fakebin:$PATH"

build_mld() {
	local source=$1 output=$2 label=$3
	if ! PATH="$path_with_fake_mld" "$compiler" build "$source" --stdlib "$stdlib" \
		--runtime none --static-runtime --static-stdlib --strip always --linker mld --sysroot "$sdk" \
		-o "$output" --verbose > "$tmp/$label.log" 2>&1; then
		cat "$tmp/$label.log" >&2
		fail "in-process mld build failed: $label"
	fi
	if grep -Fq 'external mld was invoked' "$MEH_MLD_FORBIDDEN_LOG" 2>/dev/null; then
		cat "$tmp/$label.log" >&2
		fail 'bare --linker=mld launched an external mld executable'
	fi
}

app="$tmp/out with spaces/probe"
build_mld "$tmp/source/main.meh" "$app" cold-executable
shasum -a 256 "$app" > "$tmp/executable.cold.sha256"
app_identity=$(/usr/bin/stat -f '%i:%m' "$app")
record=$(find "$MEH_CACHE_DIR/build" -name 'probe.entry' -type f -print | head -1)
[ -n "$record" ] || fail 'missing executable cache record'
record_identity=$(/usr/bin/stat -f '%i:%m' "$record")
build_mld "$tmp/source/main.meh" "$app" warm-executable
grep -Fq 'up to date (cached)' "$tmp/warm-executable.log" || {
	cat "$tmp/warm-executable.log" >&2
	fail 'warm executable build did not report a cache hit'
}
shasum -a 256 "$app" > "$tmp/executable.warm.sha256"
cmp "$tmp/executable.cold.sha256" "$tmp/executable.warm.sha256" || fail 'warm executable output changed'
[ "$(/usr/bin/stat -f '%i:%m' "$app")" = "$app_identity" ] || fail 'unchanged output was rewritten on a cache hit'
[ "$(/usr/bin/stat -f '%i:%m' "$record")" = "$record_identity" ] || fail 'cache record was rewritten on a cache hit'
/usr/bin/otool -hv "$app" | grep -q 'EXECUTE' || fail 'built output is not a Mach-O executable'
run "$app"

# Damaged output or permissions must still be restored from the snapshot.
printf 'damaged output\n' > "$app"
build_mld "$tmp/source/main.meh" "$app" restored-executable
run "$app"
chmod 0644 "$app"
build_mld "$tmp/source/main.meh" "$app" restored-permissions
[ -x "$app" ] || fail 'cache hit did not restore executable permissions'

dylib="$tmp/out with spaces/libprobe.dylib"
build_mld "$tmp/library" "$dylib" shared-library
run /usr/bin/codesign --verify --strict "$dylib"
/usr/bin/otool -hv "$dylib" | grep -q 'WEAK_DEFINES BINDS_TO_WEAK' || fail 'shared library did not retain weak-definition metadata'
xcrun dyld_info -exports "$dylib" > "$tmp/shared-library.exports"
grep -Eq '_meh\.library\.init.*\[weak-def\]' "$tmp/shared-library.exports" || {
	cat "$tmp/shared-library.exports" >&2
	fail 'shared library did not export its weak Meh initializer'
}
grep -Fq 'probe.Value' "$tmp/shared-library.exports" || {
	cat "$tmp/shared-library.exports" >&2
	fail 'shared library omitted its C-facing Value export'
}
if grep -Eq '_privateWeakValue|_autoHiddenWeakValue' "$tmp/shared-library.exports"; then
	fail 'shared library exported an internal weak definition'
fi
cat > "$tmp/dylib-probe.c" <<'C'
#include <dlfcn.h>
#include <stdint.h>

int main(int argc, char **argv)
{
	if (argc != 3) return 1;
	int global = argv[2][0] == 'g';
	void *handle = dlopen(argv[1], RTLD_NOW | (global ? RTLD_GLOBAL : RTLD_LOCAL));
	if (!handle) return 2;
	int64_t (*value)(void) = (int64_t (*)(void))dlsym(handle, "probe.Value");
	if (!value || value() != 7) return 3;
	uintptr_t **pointer = dlsym(handle, "provider_override_pointer");
	if (!pointer || !*pointer || **pointer != (global ? 42 : 17)) return 4;
	return dlclose(handle) != 0;
}
C
run /usr/bin/clang "$tmp/dylib-probe.c" -o "$tmp/dylib-probe"
# Apple coalesces the provider's pointer with this strong definition only when
# the overriding image is globally visible. Check both scopes in fresh processes.
run "$tmp/dylib-probe" "$dylib" local
run "$tmp/dylib-probe" "$dylib" global

for symbols in auto never; do
	mkdir "$tmp/$symbols"
	library="$tmp/$symbols/libprobe.dylib"
	run "$compiler" build "$tmp/library" --stdlib "$stdlib" --runtime none --static-runtime --static-stdlib \
		--linker mld --sysroot "$sdk" --strip "$symbols" -o "$library"
	run /usr/bin/nm -ap "$library"
	grep -Fq '_probe.Value' "$tmp/command.log" || fail 'missing public library symbol'
	if [ "$symbols" = never ]; then
		grep -q '_privateWeakValue$' "$tmp/command.log" || fail 'explicit retention lost a private symbol'
	elif grep -q '_privateWeakValue$' "$tmp/command.log"; then fail 'default library retained a private symbol'; fi
	run /usr/bin/codesign --verify --strict "$library"
	run "$tmp/dylib-probe" "$library" global
done

# A strong alias into a coalesced weak body retains its original bytes through
# the in-process linker, without invoking the fake external tool.
mkdir -p "$tmp/weak-reference"
cat > "$tmp/weak-reference/main.meh" <<'EOF'
@asm darwin/arm64 "weak-reference.s"
@asm darwin/arm64 "weak-duplicate.s"
extern fn callWeakValue() int64
fn main() int64 { ret callWeakValue() }
EOF
cat > "$tmp/weak-reference/weak-reference.s" <<'ASM'
.section __TEXT,__text,regular,pure_instructions
.globl _weak_value, _callWeakValue
.weak_definition _weak_value
_weak_value:
	mov w0, #1
	ret
_callWeakValue:
	b _weak_alias
.subsections_via_symbols
ASM
cat > "$tmp/weak-reference/weak-duplicate.s" <<'ASM'
.text
.globl _weak_value, _weak_alias
.weak_definition _weak_value
_weak_value:
_weak_alias: mov w0, #9
	ret
.no_dead_strip _weak_value
.subsections_via_symbols
ASM
weak_reference_app="$tmp/weak-reference-app"
if ! PATH="$path_with_fake_mld" "$compiler" build "$tmp/weak-reference/main.meh" --stdlib "$stdlib" \
	--runtime none --static-runtime --static-stdlib --strip always --linker mld --sysroot "$sdk" \
	-o "$weak_reference_app" --verbose > "$tmp/weak-reference.log" 2>&1; then
	cat "$tmp/weak-reference.log" >&2
	fail 'in-process mld rejected a referenced weak definition in an executable'
fi
weak_result=0
"$weak_reference_app" || weak_result=$?
weak_apple_app="$tmp/weak-reference-apple"
run "$compiler" build "$tmp/weak-reference/main.meh" --stdlib "$stdlib" \
	--runtime none --static-runtime --static-stdlib --strip always --sysroot "$sdk" -o "$weak_apple_app"
weak_apple_result=0
"$weak_apple_app" || weak_apple_result=$?
[ "$weak_apple_result" = 9 ] || fail 'Apple weak-alias control returned an unexpected value'
[ "$weak_result" = "$weak_apple_result" ] || fail 'coalesced weak definition differs from the Apple-linker control'
[ ! -e "$MEH_MLD_FORBIDDEN_LOG" ] || fail 'weak-definition link launched the fake PATH mld executable'

# Verify the executable signature produced after its final link step.
run /usr/bin/codesign --verify --strict "$app"

# Debug builds use the same in-process selection and produce a usable bundle.
run env PATH="$path_with_fake_mld" "$compiler" build "$tmp/source/main.meh" --stdlib "$stdlib" --runtime none \
	--static-runtime --static-stdlib --linker mld --sysroot "$sdk" --debug-info \
	-o "$tmp/debug"
run /usr/bin/dwarfdump --verify "$tmp/debug.dSYM"
run /usr/bin/codesign --verify --strict "$tmp/debug"
run "$tmp/debug"
run go build -o "$tmp/check-lines" "$root/tests/toolchain/dwarf_line_check.go"
mkdir "$tmp/debug out with spaces"
debug_library="$tmp/debug out with spaces/libprobe.dylib"
debug_line=$(awk '/^fn Value/ { print NR; exit }' "$tmp/library/main.meh")
for phase in cold warm stripped; do
	if [ "$phase" = warm ]; then rm -rf "$debug_library.dSYM"; fi
	strip_mode=auto
	if [ "$phase" = stripped ]; then strip_mode=always; fi
	run env PATH="$path_with_fake_mld" "$compiler" build "$tmp/library" --stdlib "$stdlib" --runtime none \
		--static-runtime --static-stdlib --linker mld --sysroot "$sdk" --debug-info --strip "$strip_mode" --force -o "$debug_library"
	run /usr/bin/dwarfdump --verify "$debug_library.dSYM"
	run "$tmp/check-lines" --source "$debug_library.dSYM/Contents/Resources/DWARF/libprobe.dylib" \
		"$tmp/library/main.meh:$debug_line"
	run /usr/bin/codesign --verify --strict "$debug_library"
	if [ "$phase" = stripped ]; then
		run /usr/bin/otool -l "$debug_library"
		if grep -q 'cmd LC_SYMTAB$' "$tmp/command.log"; then fail 'forced shared-library debug stripping retained symbols'; fi
	fi
	run "$tmp/dylib-probe" "$debug_library" local
	run "$tmp/dylib-probe" "$debug_library" global
done
[ ! -e "$MEH_MLD_FORBIDDEN_LOG" ] || fail 'debug build launched the fake PATH mld executable'

# Use a cacheable library to test signing policy and cache hits independently
# of the foreign assembly in the weak-definition fixture.
mkdir "$tmp/signing-library"
cat > "$tmp/signing-library/mehkfile" <<'MEH'
@inc mehk
fn targets()
{
	p = mehk.Project("example.com/signing-library")
	b = p.SharedLibrary("signing")
	b.Source("main.meh")
	b.LinkFlags("unsigned", "-Wl,-no_adhoc_codesign")
	b.LinkFlags("signed-again", "-Wl,-no_adhoc_codesign -Xlinker -adhoc_codesign")
	mehk.AddProject(p)
}
MEH
printf 'fn Value() int64 { ret 7 }\n' > "$tmp/signing-library/main.meh"
postprocess_denied='(version 1)(allow default)(deny process-exec (literal "/usr/bin/codesign") (literal "/usr/bin/strip"))(deny file-read* (literal "/usr/bin/codesign") (literal "/usr/bin/strip"))'
for strip in always never; do
	unsigned_library="$tmp/out with spaces/libunsigned-$strip.dylib"
	run /usr/bin/sandbox-exec -p "$postprocess_denied" env PATH="$path_with_fake_mld" "$compiler" build "$tmp/signing-library" --stdlib "$stdlib" --runtime none \
		--static-runtime --static-stdlib --linker mld --sysroot "$sdk" --profile unsigned --strip "$strip" -o "$unsigned_library"
	if /usr/bin/codesign -d "$unsigned_library" > "$tmp/unsigned.signature" 2>&1; then fail 'compiler ignored explicit unsigned linking'; fi
	run /usr/bin/otool -l "$unsigned_library"
	if [ "$strip" = always ]; then
		if grep -q 'cmd LC_SYMTAB$' "$tmp/command.log"; then fail 'forced shared-library stripping retained symbols'; fi
	else grep -q 'cmd LC_SYMTAB$' "$tmp/command.log" || fail 'unstripped shared library lost symbols'; fi
	unsigned_identity=$(/usr/bin/stat -f '%i:%m' "$unsigned_library")
	run env PATH="$path_with_fake_mld" "$compiler" build "$tmp/signing-library" --stdlib "$stdlib" --runtime none \
		--static-runtime --static-stdlib --linker mld --sysroot "$sdk" --profile unsigned --strip "$strip" -o "$unsigned_library"
	grep -Fq 'up to date (cached)' "$tmp/command.log" || fail 'unused signer availability changed the cache key'
	[ "$(/usr/bin/stat -f '%i:%m' "$unsigned_library")" = "$unsigned_identity" ] || fail 'unsigned cache hit rewrote the image'
done
signed_library="$tmp/out with spaces/libsigned-again.dylib"
run /usr/bin/sandbox-exec -p "$postprocess_denied" env PATH="$path_with_fake_mld" "$compiler" build "$tmp/signing-library" --stdlib "$stdlib" --runtime none \
	--static-runtime --static-stdlib --linker mld --sysroot "$sdk" --profile signed-again --strip always -o "$signed_library"
run /usr/bin/codesign --verify --strict "$signed_library"

# Exercise the executable policy, which can omit the entire native table.
mkdir "$tmp/signing-source"
cat > "$tmp/signing-source/mehkfile" <<'MEH'
@inc mehk
fn targets()
{
	p = mehk.Project("example.com/signing")
	b = p.Binary("signing")
	b.Source("main.meh")
	b.LinkFlags("unsigned", "-Wl,-no_adhoc_codesign")
	b.LinkFlags("signed-again", "-Wl,-no_adhoc_codesign -Xlinker -adhoc_codesign")
	mehk.AddProject(p)
}
MEH
printf 'fn main() int64 { ret 0 }\n' > "$tmp/signing-source/main.meh"
for strip in always never; do
	unsigned_app="$tmp/out with spaces/unsigned-$strip"
	run /usr/bin/sandbox-exec -p "$postprocess_denied" env PATH="$path_with_fake_mld" "$compiler" build "$tmp/signing-source" --stdlib "$stdlib" --runtime none \
		--static-runtime --static-stdlib --linker mld --sysroot "$sdk" --profile unsigned --strip "$strip" -o "$unsigned_app"
	if /usr/bin/codesign -d "$unsigned_app" > "$tmp/unsigned.signature" 2>&1; then fail 'executable stripping ignored unsigned linking'; fi
	/usr/bin/nm -ap "$unsigned_app" > "$tmp/unsigned.names" 2> "$tmp/unsigned.nm-errors"
	if [ "$strip" = never ]; then
		grep -q '_main$' "$tmp/unsigned.names" || fail 'unstripped executable lost its symbols'
	elif grep -q '_main$' "$tmp/unsigned.names"; then fail 'forced executable stripping retained symbols'; fi
done
signed_app="$tmp/out with spaces/signed-again"
run /usr/bin/sandbox-exec -p "$postprocess_denied" env PATH="$path_with_fake_mld" "$compiler" build "$tmp/signing-source" --stdlib "$stdlib" --runtime none \
	--static-runtime --static-stdlib --linker mld --sysroot "$sdk" --profile signed-again --strip always -o "$signed_app"
run /usr/bin/codesign --verify --strict "$signed_app"
run "$signed_app"
for generation in first second; do
	run env MEH_CACHE_DIR="$tmp/cache-$generation" "$compiler" build "$tmp/source/main.meh" \
		--stdlib "$stdlib" --runtime none --static-runtime --static-stdlib --linker mld --sysroot "$sdk" -o "$tmp/$generation"
	run /usr/bin/codesign --verify --strict "$tmp/$generation"
	run "$tmp/$generation"
done
cmp "$tmp/first" "$tmp/second" || fail 'independent signed release builds differ'
[ ! -e "$MEH_MLD_FORBIDDEN_LOG" ] || fail 'signing selection launched the fake PATH mld executable'

# An explicit executable path, including spaces, remains an external linker.
cat > "$tmp/tool paths/ld wrapper" <<'SH'
#!/bin/sh
printf '%s\n' "$@" >> "$MEH_EXTERNAL_LINK_LOG"
exec /usr/bin/ld "$@"
SH
chmod +x "$tmp/tool paths/ld wrapper"
export MEH_EXTERNAL_LINK_LOG="$tmp/external-link-arguments"
external_app="$app"
cp "$app" "$tmp/builtin-image"
run "$compiler" build "$tmp/source/main.meh" --stdlib "$stdlib" --runtime none \
	--static-runtime --static-stdlib --strip always --linker "$tmp/tool paths/ld wrapper" --sysroot "$sdk" \
	-o "$external_app" --verbose
[ -s "$MEH_EXTERNAL_LINK_LOG" ] || fail 'explicit linker wrapper was not invoked'
grep -Fqx -- '-arch' "$MEH_EXTERNAL_LINK_LOG" || fail 'wrapper did not receive Apple linker arguments'
link_output=$(awk '$0 == "-o" { getline; print; exit }' "$MEH_EXTERNAL_LINK_LOG")
[ "${link_output##*/}" = "${external_app##*/}" ] || fail 'wrapper did not receive the expected output basename'
if grep -Fq 'up to date (cached)' "$tmp/command.log"; then fail 'external linker reused the built-in mld cache entry'; fi
run "$external_app"

# Switching back must produce an in-process image. The earlier in-process
# cache record can still be reusable if the wrapper build did not replace it.
external_argument_count=$(wc -l < "$MEH_EXTERNAL_LINK_LOG")
build_mld "$tmp/source/main.meh" "$app" mld-after-external
if grep -Fq 'up to date (cached)' "$tmp/mld-after-external.log"; then
	cmp "$tmp/builtin-image" "$app" || fail 'built-in linker restored the wrong cached image'
else
	grep -Fq 'mld (in-process)' "$tmp/mld-after-external.log" || fail 'build did not return to the in-process linker'
fi
[ "$(wc -l < "$MEH_EXTERNAL_LINK_LOG")" -eq "$external_argument_count" ] || fail 'built-in link invoked the external wrapper'
run /usr/bin/codesign --verify --strict "$app"
run "$app"

# An explicit failing wrapper must fail the build. The compiler must not fall
# back to its built-in mld implementation.
cat > "$tmp/tool paths/failing linker" <<'SH'
#!/bin/sh
printf 'explicit linker invoked\n' >> "$MEH_FAILING_LINK_LOG"
exit 23
SH
chmod +x "$tmp/tool paths/failing linker"
export MEH_FAILING_LINK_LOG="$tmp/failing-linker.log"
if "$compiler" build "$tmp/source/main.meh" --stdlib "$stdlib" --runtime none \
	--static-runtime --static-stdlib --linker "$tmp/tool paths/failing linker" --sysroot "$sdk" \
	-o "$tmp/no-fallback" > "$tmp/failing-linker-output.log" 2>&1; then
	cat "$tmp/failing-linker-output.log" >&2
	fail 'failing explicit linker unexpectedly succeeded'
fi
[ -s "$MEH_FAILING_LINK_LOG" ] || fail 'failing explicit linker was not invoked'
[ ! -e "$tmp/no-fallback" ] || fail 'compiler fell back after explicit linker failure'

printf 'Darwin in-process mld linking: executable, shared-library load and Value, debug bundles and regeneration, referenced weak definitions, warm cache, codesign and explicit linker selection passed\n'
