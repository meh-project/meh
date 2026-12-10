#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: extension_namespace_unit_test.sh COMPILER FROZEN_STDLIB [CACHE_DIR]}
stdlib=${2:?frozen standard library required}
cache=${3:-}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-extension-namespaces.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Extension namespace artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/unit"
cp "$root/tests/toolchain/fixtures/extension_namespace_unit.meh" "$tmp/unit/main.meh"
{
	printf '@mod main\n@inc syntax\nextend class Analyzer\n{\n'
	for name in visibleTypeKey namespaceType namespaceTypeNodes; do sed -n "/^[[:space:]]fn $name(/,/^[[:space:]]}/p" "$root/mehc/compiler/b_analyzer_namespaces.meh"; done
	for name in registerExtension paramNames resultNames; do sed -n "/^[[:space:]]fn $name(/,/^[[:space:]]}/p" "$root/mehc/compiler/b_analyzer_sigs.meh"; done
	printf '}\n'
	sed -n '/^fn strIndexOf(/,/^}/p' "$root/mehc/compiler/a_types.meh"
} > "$tmp/unit/actual.meh"
[ -n "$cache" ] || cache="$tmp/cache"
limit=$(command -v gtimeout || command -v timeout)
unset MEH_LEAK
"$compiler" script --stdlib "${stdlib:-$root/stdlib}" "$root/tests/toolchain/localise_compiler_fixture.meh" "$tmp/unit"
MEH_CACHE_DIR="$cache" "$limit" -k 5 90 "$compiler" build "$tmp/unit" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --linker=mld -o "$tmp/check" > "$tmp/build.log" 2>&1 || { cat "$tmp/build.log" >&2; exit 1; }
MEH_LEAK=1 "$limit" -k 2 15 "$tmp/check" > "$tmp/run.log" 2>&1 || { cat "$tmp/run.log" >&2; exit 1; }
cat "$tmp/run.log"
grep -Fxq 'ok extension namespaces (21 checks)' "$tmp/run.log"
grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/run.log"
