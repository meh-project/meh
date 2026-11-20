#!/bin/sh
set -eu
compiler=${1:?usage: arm64_function_frame_test.sh COMPILER STDLIB}
stdlib=${2:?usage: arm64_function_frame_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-function-frame.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Function frame artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run() {
	if ! "$@" > "$tmp/command.log" 2>&1; then printf 'failed command: %s\n' "$*" >&2; cat "$tmp/command.log" >&2; exit 1; fi
}
mkdir "$tmp/unit"
cp "$root/mehc/arm64_function_frame.meh" "$root/mehc/arm64_stack_instructions.meh" "$root/mehc/arm64_frame_instructions.meh" "$root/mehc/arm64_instruction_output.meh" "$root/mehc/arm64_code.meh" "$root/mehc/arm64_frame_saved_code.meh" "$root/mehc/arm64_frame_output.meh" "$root/mehc/arm64_output_code.meh" "$root/tests/toolchain/fixtures/arm64_function_frame/"*.meh "$tmp/unit/"
printf '@mod mehc\n@inc arm64obj\n' > "$tmp/unit/locations.meh"
sed -n '/^fn arm64DebugLocationCode(/,/^}/p' "$root/mehc/arm64_debug_info.meh" >> "$tmp/unit/locations.meh"
sed -n '/^fn arm64Label(/,/^}/p' "$root/mehc/arm64_backend_object.meh" >> "$tmp/unit/locations.meh"
cp -R "$root/tests/object/reloccheck" "$tmp/unit/"
timeout=$(command -v gtimeout || command -v timeout)
mc=$(sh "$root/scripts/llvm-tool.sh" llvm-mc)
ruby "$root/tests/toolchain/localise_compiler_fixture.rb" "$tmp/unit"
for backend in '' llvm; do
	run env MEH_BACKEND="$backend" MEH_CACHE_DIR="$tmp/cache" "$timeout" -k 5 180 "$compiler" build "$tmp/unit" --stdlib "$stdlib" --static-runtime --static-stdlib --strip never -o "$tmp/test" --force
	MEH_FRAME_OUTPUT="$tmp/generated" "$timeout" -k 5 30 "$tmp/test"
	for source in generated generated.reference; do
		run /usr/bin/clang -target arm64-apple-macos11 -c "$tmp/$source.s" -o "$tmp/apple.o"
		run "$mc" -triple=aarch64-apple-macos11 -filetype=obj "$tmp/$source.s" -o "$tmp/llvm.o"
		for control in apple llvm; do MEH_FRAME_OUTPUT="$tmp/generated" MEH_FRAME_CONTROL="$tmp/$control.o" "$timeout" -k 5 30 "$tmp/test"; done
	done
done
printf 'ARM64 function frames: structured exits/source rows, boundaries, invalid labels, guard/start positions and assembler bytes/relocations passed\n'
