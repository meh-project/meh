#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: arm64_global_addresses_test.sh COMPILER}
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-global-addresses.XXXXXX")
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Global address artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run() {
	if ! "$@" > "$tmp/command.log" 2>&1; then
		printf 'failed command: %s\n' "$*" >&2; cat "$tmp/command.log" >&2; exit 1
	fi
}
mkdir "$tmp/unit"
printf '@mod mehc\n@inc arm64\n@inc arm64obj\n' > "$tmp/unit/addresses.meh"
sed -n '/^fn arm64GlobalAddressInstructions/,$p' "$root/mehc/arm64_shared_imports.meh" >> "$tmp/unit/addresses.meh"
cp "$root/mehc/arm64_instruction_output.meh" "$root/tests/toolchain/fixtures/arm64_global_addresses_unit.meh" "$tmp/unit/"
cp "$root/mehc/arm64_code.meh" "$tmp/unit/"
for file in arm64_global_value_code arm64_normalise_code; do
	sed '/^@inc compiler$/d' "$root/mehc/$file.meh" > "$tmp/unit/$file.meh"
done
sed '/^@inc compiler$/d' "$root/mehc/arm64_tsan_access_code.meh" > "$tmp/unit/tsan.meh"
cp "$root/mehc/arm64_raw_access_code.meh" "$tmp/unit/"
printf '@mod mehc\n@inc arm64\n@inc arm64obj\n' > "$tmp/unit/tsan_helpers.meh"
sed -n '/^fn arm64RawValueCode(/,/^}/p' "$root/mehc/arm64_raw_scalar_code.meh" >> "$tmp/unit/tsan_helpers.meh"
sed -n '/^fn arm64CallCode(/,/^}/p' "$root/mehc/arm64_control_code.meh" >> "$tmp/unit/tsan_helpers.meh"
sed -n '/^fn arm64IntegerMoveCode(/,/^}/p' "$root/mehc/arm64_local_cache_code.meh" >> "$tmp/unit/tsan_helpers.meh"
sed -n '/^fn arm64OwnerMoveCode(/,/^}/p' "$root/mehc/arm64_local_owner_code.meh" >> "$tmp/unit/tsan_helpers.meh"
printf '@mod mehc\n@inc arm64\n@inc arm64obj\n@inc strings\n' > "$tmp/unit/output.meh"
sed -n '/^fn arm64PlainCodeLabel/,$p' "$root/mehc/arm64_output_code.meh" >> "$tmp/unit/output.meh"
printf '@mod mehc\n' > "$tmp/unit/ownership.meh"
sed -n '/^fn arm64StoreOwnedGlobalCode(/,/^}/p' "$root/mehc/arm64_struct_globals.meh" |
	sed '/arm64BasicRecord(t, s)/d' >> "$tmp/unit/ownership.meh"
sed -n '/^fn arm64StoreInterfaceGlobalCode(/,/^}/p' "$root/mehc/arm64_interface_globals.meh" >> "$tmp/unit/ownership.meh"
cp "$root/tests/toolchain/fixtures/arm64_global_ownership_unit.meh" "$tmp/unit/"
cp -R "$root/tests/object/reloccheck" "$tmp/unit/"
export MEH_CACHE_DIR="$tmp/cache"
mc=$(sh "$root/scripts/llvm-tool.sh" llvm-mc)
timeout=$(command -v gtimeout || command -v timeout)
ruby "$root/tests/toolchain/localise_compiler_fixture.rb" "$tmp/unit"
for backend in '' llvm; do
	run env MEH_BACKEND="$backend" "$timeout" -k 5 180 "$compiler" build "$tmp/unit" --stdlib "$root/stdlib" --static-runtime --static-stdlib --strip never -o "$tmp/test" --force
	MEH_GLOBAL_ADDRESS_OUTPUT="$tmp/generated" "$timeout" -k 5 30 "$tmp/test"
	for source in generated generated.reference; do
		run /usr/bin/clang -target arm64-apple-macos11 -c "$tmp/$source.s" -o "$tmp/apple.o"
		run "$mc" -triple=aarch64-apple-macos11 -filetype=obj "$tmp/$source.s" -o "$tmp/llvm.o"
		for control in apple llvm; do
			MEH_GLOBAL_ADDRESS_OUTPUT="$tmp/generated" MEH_GLOBAL_ADDRESS_CONTROL="$tmp/$control.o" "$timeout" -k 5 30 "$tmp/test"
		done
	done
	for invalid in owned imported; do
		if MEH_GLOBAL_ADDRESS_INVALID="$invalid" "$timeout" -k 5 30 "$tmp/test" > "$tmp/invalid.log" 2>&1; then exit 1; else status=$?; fi
		test "$status" = 1
		grep -q 'error: .*assembly name' "$tmp/invalid.log"
	done
done
printf 'ARM64 globals: both backends and assembler byte/relocation controls passed\n'
