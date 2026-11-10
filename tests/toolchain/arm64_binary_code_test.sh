#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: arm64_binary_code_test.sh COMPILER STDLIB}
stdlib=${2:?usage: arm64_binary_code_test.sh COMPILER STDLIB}
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-arm64-binary.XXXXXX")
cleanup() {
	result=$?
	if [ "$result" = 0 ]; then rm -rf "$tmp"; else printf 'ARM64 binary artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run() {
	if ! "$@" > "$tmp/command.log" 2>&1; then
		printf 'failed command: %s\n' "$*" >&2; cat "$tmp/command.log" >&2; exit 1
	fi
}
mkdir "$tmp/unit"
cp "$root/mehc/arm64_code.meh" "$root/mehc/arm64_instruction_output.meh" "$root/mehc/arm64_binary_instructions.meh" "$root/tests/toolchain/fixtures/arm64_binary_code_unit.meh" "$tmp/unit/"
cp "$root/mehc/arm64_integer_operands.meh" "$root/mehc/arm64_stack_instructions.meh" "$root/tests/toolchain/fixtures/arm64_integer_operands_unit.meh" "$tmp/unit/"
sed '/^@inc compiler$/d' "$root/mehc/arm64_binary_code.meh" > "$tmp/unit/binary.meh"
cp -R "$root/tests/object/reloccheck" "$tmp/unit/"
export MEH_CACHE_DIR="$tmp/cache"
timeout=$(command -v gtimeout || command -v timeout)
mc=$(sh "$root/scripts/llvm-tool.sh" llvm-mc)
run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -c "$root/tests/toolchain/fixtures/arm64_reference/arm64_binary_check.c" -o "$tmp/check.o"
ruby "$root/tests/toolchain/localise_compiler_fixture.rb" "$tmp/unit"
for backend in '' llvm; do
	run env MEH_BACKEND="$backend" "$timeout" -k 5 180 "$compiler" build "$tmp/unit" --stdlib "$stdlib" --static-runtime --static-stdlib --strip never -o "$tmp/test" --force
	MEH_ARM64_BINARY_OUTPUT="$tmp/generated" "$timeout" -k 5 30 "$tmp/test"
	for source in generated generated.reference; do
		run /usr/bin/clang -target arm64-apple-macos11 -c "$tmp/$source.s" -o "$tmp/apple.o"
		run "$mc" -triple=aarch64-apple-macos11 -filetype=obj "$tmp/$source.s" -o "$tmp/llvm.o"
		for control in apple llvm; do
			MEH_ARM64_BINARY_OUTPUT="$tmp/generated" MEH_ARM64_BINARY_CONTROL="$tmp/$control.o" "$timeout" -k 5 30 "$tmp/test"
		done
		for object in generated apple llvm; do
			run /usr/bin/clang "$tmp/$object.o" "$tmp/check.o" -o "$tmp/check"
			"$timeout" -k 5 15 "$tmp/check"
		done
	done
	for invalid in register condition accumulator shift; do
		if MEH_ARM64_BINARY_INVALID="$invalid" "$timeout" -k 5 30 "$tmp/test" > "$tmp/invalid.log" 2>&1; then exit 1; else result=$?; fi
		test "$result" = 1
		grep -q '^error: ' "$tmp/invalid.log"
	done
done
printf 'ARM64 integer operators: runtime references, hook order and assembler byte controls passed\n'
