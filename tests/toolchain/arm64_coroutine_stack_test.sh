#!/bin/sh
set -eu
compiler=${1:?usage: arm64_coroutine_stack_test.sh COMPILER STDLIB}
stdlib=${2:?usage: arm64_coroutine_stack_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-coroutine-stack.XXXXXX")
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Coroutine stack artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run() {
	if ! "$@" > "$tmp/command.log" 2>&1; then
		printf 'failed command: %s\n' "$*" >&2; cat "$tmp/command.log" >&2; exit 1
	fi
}
mkdir "$tmp/unit"
cp "$root/mehc/arm64_coroutine_stack.meh" "$root/mehc/arm64_coroutine_policy.meh" "$root/mehc/arm64_constants.meh" \
	"$root/mehc/arm64_stack_instructions.meh" "$root/mehc/arm64_instruction_output.meh" \
	"$root/tests/toolchain/fixtures/arm64_coroutine_stack_unit.meh" "$tmp/unit/"
cp -R "$root/tests/object/reloccheck" "$tmp/unit/"
timeout=$(command -v gtimeout || command -v timeout)
mc=$(sh "$root/scripts/llvm-tool.sh" llvm-mc)
sed -n '/^const Arm64CodeFeatures:/p' "$root/mehc/arm64_code.meh" >> "$tmp/unit/arm64_instruction_output.meh"
ruby "$root/tests/toolchain/localise_compiler_fixture.rb" "$tmp/unit"
for backend in '' llvm; do
	run env MEH_BACKEND="$backend" MEH_CACHE_DIR="$tmp/cache" "$timeout" -k 5 180 "$compiler" build "$tmp/unit" \
		--stdlib "$stdlib" --static-runtime --static-stdlib --strip never -o "$tmp/test" --force
	MEH_COROUTINE_STACK_OUTPUT="$tmp/generated" "$timeout" -k 5 30 "$tmp/test"
	for source in generated generated.reference; do
		run /usr/bin/clang -target arm64-apple-macos11 -c "$tmp/$source.s" -o "$tmp/apple.o"
		run "$mc" -triple=aarch64-apple-macos11 -filetype=obj "$tmp/$source.s" -o "$tmp/llvm.o"
		for control in apple llvm; do
			MEH_COROUTINE_STACK_OUTPUT="$tmp/generated" MEH_COROUTINE_STACK_CONTROL="$tmp/$control.o" "$timeout" -k 5 30 "$tmp/test"
		done
	done
	run /usr/bin/clang -target arm64-apple-macos11 "$root/tests/toolchain/fixtures/arm64_coroutine_stack/preserve.c" \
		"$root/tests/toolchain/fixtures/arm64_coroutine_stack/preserve.s" "$tmp/generated.probe.s" -o "$tmp/preserve"
	"$timeout" -k 5 30 "$tmp/preserve"
	run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -target arm64-apple-macos11 \
		"$root/tests/toolchain/fixtures/arm64_coroutine_stack/arithmetic.c" "$tmp/generated.arithmetic.s" -o "$tmp/arithmetic"
	"$timeout" -k 5 30 "$tmp/arithmetic"
done
printf 'ARM64 coroutine stack: native/LLVM producers match both assembler controls and preserve register banks across growth\n'
