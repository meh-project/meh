#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: arm64_teardown_field_unit_test.sh COMPILER FROZEN_STDLIB [CACHE_DIR]}
stdlib=${2:?frozen standard library required}
cache=${3:-}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-teardown-field.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Teardown field artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/unit"
cp "$root/tests/toolchain/fixtures/arm64_teardown_field_unit.meh" "$tmp/unit/main.meh"
{
	printf '@mod mehc\n@inc arm64\n'
	sed -n '/^fn arm64LogicalImmediate(/,/^}/p; /^fn arm64WideConstant(/,/^}/p; /^fn arm64ConstantInstructions(/,/^}/p' "$root/mehc/arm64/lowering/expressions/arm64_constants.meh"
	sed '/^@/d' "$root/mehc/arm64/lowering/statements/arm64_raw_access_code.meh"
	sed -n '/^fn arm64RawValueCode(/,/^}/p' "$root/mehc/arm64/lowering/statements/arm64_raw_scalar_code.meh"
	sed -n '/^fn arm64VariantPayloadAddressCode(/,/^}/p' "$root/mehc/arm64/lowering/aggregates/arm64_variant_match_code.meh"
	sed '/^@/d' "$root/mehc/arm64/lowering/aggregates/arm64_teardown_field_code.meh"
} > "$tmp/unit/actual.meh"
[ -n "$cache" ] || cache="$tmp/cache"
limit=$(command -v gtimeout || command -v timeout)
unset MEH_LEAK
"$compiler" script --stdlib "${stdlib:-$root/stdlib}" "$root/tests/toolchain/localise_compiler_fixture.meh" "$tmp/unit"
MEH_CACHE_DIR="$cache" "$limit" -k 5 90 "$compiler" build "$tmp/unit" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --linker=mld -o "$tmp/check" > "$tmp/build.log" 2>&1 || { cat "$tmp/build.log" >&2; exit 1; }
MEH_LEAK=1 "$limit" -k 2 15 "$tmp/check" > "$tmp/run.log" 2>&1 || { cat "$tmp/run.log" >&2; exit 1; }
cat "$tmp/run.log"
grep -Fxq 'teardown field checks: 136' "$tmp/run.log"
grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/run.log"
