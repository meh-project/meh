#!/bin/sh
set -eu
compiler=${1:?usage: arm64_unwind_test.sh COMPILER STDLIB}
stdlib=${2:?usage: arm64_unwind_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-unwind.XXXXXX")
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Unwind artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run() {
	if ! "$@" > "$tmp/command.log" 2>&1; then
		printf 'failed command: %s\n' "$*" >&2; cat "$tmp/command.log" >&2; exit 1
	fi
}
mkdir "$tmp/unit"
cp "$root/mehc/arm64_unwind.meh" "$root/mehc/arm64_dwarf_leb.meh" "$root/mehc/arm64_data.meh" "$root/mehc/arm64_instruction_output.meh" "$root/tests/toolchain/fixtures/arm64_unwind_unit.meh" "$tmp/unit/"
printf '@mod mehc\n' > "$tmp/unit/frame_validation.meh"
sed -n '/^fn arm64FrameSizeError/,/^}/p' "$root/mehc/arm64_frame_instructions.meh" >> "$tmp/unit/frame_validation.meh"
timeout=$(command -v gtimeout || command -v timeout)
mc=$(sh "$root/scripts/llvm-tool.sh" llvm-mc)
dump=$(sh "$root/scripts/llvm-tool.sh" llvm-dwarfdump)
run go build -o "$tmp/check" "$root/tests/toolchain/unwind_check.go"
sed -n '/^const Arm64CodeFeatures:/p' "$root/mehc/arm64_code.meh" >> "$tmp/unit/arm64_instruction_output.meh"
ruby "$root/tests/toolchain/localise_compiler_fixture.rb" "$tmp/unit"
for backend in '' llvm; do
	run env MEH_BACKEND="$backend" MEH_CACHE_DIR="$tmp/cache" "$timeout" -k 5 180 "$compiler" build "$tmp/unit" --stdlib "$stdlib" --static-runtime --static-stdlib --strip never -o "$tmp/test" --force
	MEH_UNWIND_OUTPUT="$tmp/generated" "$timeout" -k 5 30 "$tmp/test"
	for assembler in apple llvm; do
		for source in generated generated.reference; do
			if [ "$assembler" = apple ]; then
				run /usr/bin/clang -target arm64-apple-macos11 -c "$tmp/$source.s" -o "$tmp/$source-$assembler.o"
			else
				run "$mc" -triple=aarch64-apple-macos11 -filetype=obj "$tmp/$source.s" -o "$tmp/$source-$assembler.o"
			fi
		done
	done
	for object in generated generated-apple generated-llvm generated.reference-apple generated.reference-llvm; do
		"$timeout" -k 5 15 "$dump" --eh-frame "$tmp/$object.o" > "$tmp/$object.o.eh.txt"
	done
	"$timeout" -k 5 60 "$tmp/check" "$tmp/generated.o" "$tmp/generated-apple.o" "$tmp/generated-llvm.o" "$tmp/generated.reference-apple.o" "$tmp/generated.reference-llvm.o"
	for object in generated generated-apple generated-llvm generated.reference-apple generated.reference-llvm; do
		run /usr/bin/clang -O0 -fno-omit-frame-pointer -Wl,-dead_strip "$root/tests/toolchain/fixtures/arm64_unwind/backtrace.c" "$tmp/$object.o" -o "$tmp/backtrace"
		if nm "$tmp/backtrace" | grep -q '_unwind_probe_unused'; then
			echo 'ARM64 unwind: unused function survived dead stripping' >&2; exit 1
		fi
		"$timeout" -k 5 15 "$tmp/backtrace"
	done
done
printf 'ARM64 unwind: native/LLVM producers match Apple/LLVM CFI and unwind through all generated frames\n'
