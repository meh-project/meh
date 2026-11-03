#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: arm64_instruction_format_test.sh COMPILER}
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
tmp=$(mktemp -d /tmp/meh-instruction-format.XXXXXX)
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Instruction formatting artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run() {
	if ! "$@" > "$tmp/command.log" 2>&1; then
		printf 'failed command: %s\n' "$*" >&2
		cat "$tmp/command.log" >&2; exit 1
	fi
}
export MEH_CACHE_DIR="$tmp/cache"
mkdir "$tmp/unit"
cp "$root/tests/object/arm64_instruction_format.meh" "$root/mehc/arm64_instruction_output.meh" "$tmp/unit/"
cp -R "$root/tests/object/reloccheck" "$tmp/unit/"
mc=$(sh "$root/scripts/llvm-tool.sh" llvm-mc)
timeout=$(command -v gtimeout || command -v timeout)
sed -n '/^const Arm64CodeFeatures:/p' "$root/mehc/arm64_code.meh" >> "$tmp/unit/arm64_instruction_output.meh"
for backend in '' llvm; do
	run env MEH_BACKEND="$backend" "$timeout" -k 5 180 "$compiler" build "$tmp/unit" --stdlib "$root/stdlib" --static-runtime --static-stdlib --strip never -o "$tmp/test" --force
	MEH_INSTRUCTION_FORMAT_OUTPUT="$tmp/generated" "$timeout" -k 5 30 "$tmp/test"
	for source in generated generated.reference; do
		run /usr/bin/clang -target arm64-apple-macos11 -c "$tmp/$source.s" -o "$tmp/apple.o"
		run "$mc" -triple=aarch64-apple-macos11 -filetype=obj "$tmp/$source.s" -o "$tmp/llvm.o"
		for control in apple llvm; do
			MEH_INSTRUCTION_FORMAT_OUTPUT="$tmp/generated" MEH_INSTRUCTION_FORMAT_CONTROL="$tmp/$control.o" "$timeout" -k 5 30 "$tmp/test"
		done
	done
done
printf 'ARM64 instruction formatting: both backends, independent spellings and both assembler byte/relocation controls passed\n'
