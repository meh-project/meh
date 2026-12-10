#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: function_lookup_unit_test.sh COMPILER [STDLIB]}
stdlib=${2:-"$root/stdlib"}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
temporary_root=${TMPDIR:-"$root/.bench-work"}
mkdir -p "$temporary_root"
tmp=$(mktemp -d "$temporary_root/meh-function-lookup-unit.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$tmp"; else printf 'Function lookup artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/unit"
cp "$root/tests/toolchain/fixtures/function_lookup_unit.meh" "$tmp/unit/unit.meh"
printf '@mod main\n@inc syntax\n@inc strings\nextend class Analyzer\n{\n' > "$tmp/unit/producer.meh"
for name in directCallName directCallAccessError moduleCallSignature; do
	sed -n "/^[[:space:]]fn $name(/,/^[[:space:]]}/p" "$root/mehc/compiler/call_lookup.meh" >> "$tmp/unit/producer.meh"
done
sed -n '/^[[:space:]]fn isLowerFirst(/,/^[[:space:]]}/p' "$root/mehc/compiler/e_calls_intrinsics.meh" >> "$tmp/unit/producer.meh"
sed -n '/^[[:space:]]fn isDotModule(/,/^[[:space:]]}/p' "$root/mehc/compiler/b_analyzer_loader.meh" >> "$tmp/unit/producer.meh"
sed -n '/^[[:space:]]fn emissionItems(/,/^[[:space:]]}/p' "$root/mehc/compiler/b_analyzer_emit.meh" >> "$tmp/unit/producer.meh"
printf '}\n' >> "$tmp/unit/producer.meh"
sed -n '/^fn strIndexOf(/,/^}/p' "$root/mehc/compiler/a_types.meh" >> "$tmp/unit/producer.meh"
sed -n '/^fn IntrinsicCallName(/,/^}/p' "$root/mehc/compiler/intrinsics_lookup.meh" >> "$tmp/unit/producer.meh"
"$compiler" script --stdlib "${stdlib:-$root/stdlib}" "$root/tests/toolchain/localise_compiler_fixture.meh" "$tmp/unit"
if ! MEH_CACHE_DIR="$tmp/cache" "$compiler" build "$tmp/unit" --stdlib "$stdlib" --static-runtime --static-stdlib -o "$tmp/test" > "$tmp/build.log" 2>&1; then cat "$tmp/build.log" >&2; exit 1; fi
"$tmp/test"
