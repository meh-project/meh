#!/bin/sh
set -eu
compiler=${1:?usage: arm64_tsan_bridge_test.sh COMPILER STDLIB}
stdlib=${2:?usage: arm64_tsan_bridge_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-tsan-bridge.XXXXXX")
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Sanitizer bridge artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run() {
	if ! "$@" > "$tmp/command.log" 2>&1; then printf 'failed command: %s\n' "$*" >&2; cat "$tmp/command.log" >&2; exit 1; fi
}
mkdir "$tmp/unit"
cp "$root/mehc/arm64_code.meh" "$root/mehc/arm64_stack_instructions.meh" "$root/mehc/arm64_stack_loads.meh" "$root/mehc/arm64_instruction_output.meh" "$root/tests/toolchain/fixtures/arm64_tsan_bridge_unit.meh" "$tmp/unit/"
sed '/^@inc compiler$/d' "$root/mehc/arm64_tsan_bridge_code.meh" > "$tmp/unit/bridge.meh"
printf '@mod mehc\n@inc arm64\n@inc arm64obj\n' > "$tmp/unit/call.meh"
sed -n '/^fn arm64CallCode(/,/^}/p' "$root/mehc/arm64_control_code.meh" >> "$tmp/unit/call.meh"
printf '@mod mehc\n@inc arm64obj\n@inc strings\n' > "$tmp/unit/format.meh"
sed -n '/^fn arm64NativeProgramAssembly(/,$p' "$root/mehc/arm64_native_program.meh" >> "$tmp/unit/format.meh"
cp -R "$root/tests/object/reloccheck" "$tmp/unit/"
timeout=$(command -v gtimeout || command -v timeout)
mc=$(sh "$root/scripts/llvm-tool.sh" llvm-mc)
run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -c "$root/tests/toolchain/fixtures/arm64_tsan_bridge/probe.c" -o "$tmp/check.o"
run /usr/bin/clang -c "$root/tests/toolchain/fixtures/arm64_tsan_bridge/probe.s" -o "$tmp/probe.o"
ruby "$root/tests/toolchain/localise_compiler_fixture.rb" "$tmp/unit"
for backend in '' llvm; do
	run env MEH_BACKEND="$backend" MEH_CACHE_DIR="$tmp/cache" "$timeout" -k 5 180 "$compiler" build "$tmp/unit" --stdlib "$stdlib" --static-runtime --static-stdlib --strip never -o "$tmp/test" --force
	MEH_TSAN_BRIDGE_OUTPUT="$tmp/generated" "$timeout" -k 5 30 "$tmp/test"
	for source in generated generated.reference; do
		run /usr/bin/clang -target arm64-apple-macos11 -c "$tmp/$source.s" -o "$tmp/apple.o"
		run "$mc" -triple=aarch64-apple-macos11 -filetype=obj "$tmp/$source.s" -o "$tmp/llvm.o"
		for control in apple llvm; do MEH_TSAN_BRIDGE_OUTPUT="$tmp/generated" MEH_TSAN_BRIDGE_CONTROL="$tmp/$control.o" "$timeout" -k 5 30 "$tmp/test"; done
		for object in generated apple llvm; do
			run /usr/bin/clang "$tmp/$object.o" "$tmp/check.o" "$tmp/probe.o" -o "$tmp/check"
			"$timeout" -k 5 15 "$tmp/check"
		done
	done
done
printf 'ARM64 sanitizer bridges: both producers match Apple/LLVM objects and preserve GP/SIMD/flags across callbacks\n'
