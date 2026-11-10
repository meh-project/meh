#!/usr/bin/env bash
set -euo pipefail
compiler=${1:?compiler path required}
stdlib=${2:?standard library path required}
baseline=${3:-}
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-arm64-constants.XXXXXX")
cleanup() {
	status=$?
	if (( status == 0 )); then rm -rf "$tmp"; else printf 'constant test artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
mkdir "$tmp/unit"
cp "$root/mehc/arm64_constants.meh" "$root/tests/toolchain/fixtures/arm64_constants_unit.meh" "$tmp/unit/"
cp "$root/mehc/arm64_instruction_output.meh" "$tmp/unit/"
cp -R "$root/tests/arm64/arm64check" "$tmp/unit/"
timeout_bin=$(command -v gtimeout || command -v timeout)
mc=$(sh "$root/scripts/llvm-tool.sh" llvm-mc)
sed -n '/^const Arm64CodeFeatures:/p' "$root/mehc/arm64_code.meh" >> "$tmp/unit/arm64_instruction_output.meh"
for backend in '' llvm; do
	name=${backend:-direct}
ruby "$root/tests/toolchain/localise_compiler_fixture.rb" "$tmp/unit"
	MEH_BACKEND=$backend MEH_CACHE_DIR="$tmp/cache" "$timeout_bin" -k 5 180 "$compiler" build "$tmp/unit" \
		--stdlib "$stdlib" --static-runtime --static-stdlib --emit-asm -o "$tmp/$name" --force \
		> "$tmp/$name.log" 2>&1 || { cat "$tmp/$name.log" >&2; exit 1; }
	MEH_ARM64_ASSEMBLY="$tmp/instructions.s" "$timeout_bin" -k 5 30 "$tmp/$name" "$tmp/check-$name.s"
	/usr/bin/clang -target arm64-apple-macos11 -c "$tmp/instructions.s" -o "$tmp/apple.o"
	"$mc" -triple=aarch64-apple-macos11 -filetype=obj "$tmp/instructions.s" -o "$tmp/llvm.o"
	for control in apple llvm; do
		MEH_ARM64_OBJECT="$tmp/$control.o" "$timeout_bin" -k 5 30 "$tmp/$name" "$tmp/check-$name.s"
	done
	/usr/bin/clang "$tmp/check-$name.s" -o "$tmp/check-$name"
	"$tmp/check-$name"
done
if [[ -n $baseline ]]; then
	if ! MEH_BACKEND= MEH_CACHE_DIR="$tmp/cache" "$timeout_bin" -k 5 180 "$baseline" build "$tmp/unit" \
		--stdlib "$stdlib" --static-runtime --static-stdlib --emit-asm -o "$tmp/baseline" --force \
		> "$tmp/baseline.log" 2>&1; then
		cat "$tmp/baseline.log" >&2; exit 1
	fi
	cmp "$tmp/direct.s" "$tmp/baseline.s"
	printf 'ARM64 constants: compiled assembly matches the supplied baseline exactly\n'
fi
printf 'ARM64 constants: typed instruction bytes match both assemblers; logical/MOV sequences execute correctly\n'
