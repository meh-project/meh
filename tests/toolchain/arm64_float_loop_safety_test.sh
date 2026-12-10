#!/usr/bin/env bash
set -euo pipefail
compiler=${1:?compiler path required}
stdlib=${2:?standard library path required}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-arm64-float-loop-safety.XXXXXX")
cleanup() {
	status=$?
	if ((status == 0)); then rm -rf "$tmp"; else printf 'float loop safety artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
mkdir "$tmp/unit"
cp "$root/tests/toolchain/fixtures/arm64_loop_cache_reference.meh" \
	"$root/tests/toolchain/fixtures/arm64_float_loop_safety_unit.meh" "$tmp/unit/"
cp "$root/mehc/arm64/lowering/statements/arm64_code.meh" "$root/mehc/arm64/object/arm64_instruction_output.meh" \
	"$root/mehc/arm64/machine/arm64_loop_cache_queries.meh" \
	"$root/tests/toolchain/fixtures/arm64_loop_cache_code_unit.meh" "$tmp/unit/"
printf '@mod mehc\n@inc arm64\n@inc arm64obj\n@inc strings\n' > "$tmp/unit/output.meh"
sed -n '/^fn arm64PlainCodeLabel/,$p' "$root/mehc/arm64/object/arm64_output_code.meh" >> "$tmp/unit/output.meh"
timeout_bin=$(command -v gtimeout || command -v timeout)
for backend in '' llvm; do
	name=${backend:-direct}
"$compiler" script --stdlib "${stdlib:-$root/stdlib}" "$root/tests/toolchain/localise_compiler_fixture.meh" "$tmp/unit"
	if ! MEH_BACKEND=$backend MEH_CACHE_DIR="$tmp/cache" "$timeout_bin" -k 5 180 \
		"$compiler" build "$tmp/unit" --stdlib "$stdlib" --runtime full --static-runtime \
		--static-stdlib --force -o "$tmp/$name" > "$tmp/$name.log" 2>&1; then
		cat "$tmp/$name.log" >&2; exit 1
	fi
	"$timeout_bin" -k 5 20 "$tmp/$name"
done
