#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: value_registration_test.sh COMPILER [STDLIB]}
stdlib=${2:-"$root/stdlib"}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-value-registration.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Value registration artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/unit"
cp "$root/tests/toolchain/fixtures/value_registration_unit.meh" "$tmp/unit/unit.meh"
printf '@mod main\n@inc syntax\nextend class Analyzer\n{\n' > "$tmp/unit/producer.meh"
for name in declarationKey dotValueKey constantKey globalKey valueNameAvailable qualifyConstant qualifyGlobal bindConstant bindGlobal; do
	sed -n "/^[[:space:]]fn $name(/,/^[[:space:]]}/p" "$root/mehc/compiler/b_analyzer_namespaces.meh" >> "$tmp/unit/producer.meh"
done
for name in registerConst registerGlobal isDotModule; do
	sed -n "/^[[:space:]]fn $name(/,/^[[:space:]]}/p" "$root/mehc/compiler/b_analyzer_loader.meh" >> "$tmp/unit/producer.meh"
done
printf '}\n' >> "$tmp/unit/producer.meh"
"$compiler" script --stdlib "${stdlib:-$root/stdlib}" "$root/tests/toolchain/localise_compiler_fixture.meh" "$tmp/unit"
if ! MEH_CACHE_DIR="$tmp/cache" "$compiler" build "$tmp/unit" --stdlib "$stdlib" \
	--static-runtime --static-stdlib -o "$tmp/test" > "$tmp/build.log" 2>&1; then
	cat "$tmp/build.log" >&2; exit 1
fi
"$tmp/test"
