#!/usr/bin/env bash
set -euo pipefail
compiler=${1:?compiler path required}
stdlib=${2:?standard library path required}
baseline=${3:-}
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-stack-instructions.XXXXXX")
cleanup() {
	status=$?
	if ((status == 0)); then rm -rf "$tmp"; else printf 'Stack instruction artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
run() {
	if ! "$@" > "$tmp/command.log" 2>&1; then
		printf 'failed command: %s\n' "$*" >&2; cat "$tmp/command.log" >&2; exit 1
	fi
}
mkdir "$tmp/unit"
cp "$root/mehc/arm64_stack_instructions.meh" "$root/mehc/arm64_stack_loads.meh" "$root/mehc/arm64_stack_stores.meh" "$root/mehc/arm64_frame_instructions.meh" "$root/mehc/arm64_instruction_output.meh" "$root/tests/toolchain/fixtures/arm64_stack_instructions_unit.meh" "$tmp/unit/"
cp -R "$root/tests/arm64/arm64check" "$tmp/unit/"
export MEH_CACHE_DIR="$tmp/cache"
timeout_bin=$(command -v gtimeout || command -v timeout)
mc=$(sh "$root/scripts/llvm-tool.sh" llvm-mc)
sed -n '/^const Arm64CodeFeatures:/p' "$root/mehc/arm64_code.meh" >> "$tmp/unit/arm64_instruction_output.meh"
for backend in '' llvm; do
	name=${backend:-direct}
ruby "$root/tests/toolchain/localise_compiler_fixture.rb" "$tmp/unit"
	run env MEH_BACKEND="$backend" "$timeout_bin" -k 5 180 "$compiler" build "$tmp/unit" --stdlib "$stdlib" --static-runtime --static-stdlib --emit-asm -o "$tmp/$name" --force
	MEH_ARM64_ASSEMBLY="$tmp/instructions.s" "$timeout_bin" -k 5 30 "$tmp/$name" "$tmp/check.s"
	run /usr/bin/clang -target arm64-apple-macos11 -c "$tmp/instructions.s" -o "$tmp/apple.o"
	run "$mc" -triple=aarch64-apple-macos11 -filetype=obj "$tmp/instructions.s" -o "$tmp/llvm.o"
	for control in apple llvm; do
		MEH_ARM64_OBJECT="$tmp/$control.o" "$timeout_bin" -k 5 30 "$tmp/$name" "$tmp/check.s"
	done
	run /usr/bin/clang "$tmp/check.s" -o "$tmp/check"
	"$tmp/check"
done
if [[ -n $baseline ]]; then
	run env MEH_BACKEND= "$timeout_bin" -k 5 180 "$baseline" build "$tmp/unit" --stdlib "$stdlib" --static-runtime --static-stdlib --emit-asm -o "$tmp/baseline" --force
	cmp "$tmp/direct.s" "$tmp/baseline.s"
	printf 'Stack instructions: compiled assembly matches the supplied baseline exactly\n'
fi
printf 'Stack instructions: both backends/assemblers, boundaries, register banks and runtime SP/address/load/store/spill/frame checks passed\n'
