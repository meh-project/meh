#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: runtime_assembly_dependencies_test.sh COMPILER [STDLIB]}
stdlib=${2:-$root/stdlib}
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-assembly-dependencies.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$work"; else printf 'Assembly dependency artefacts: %s\n' "$work" >&2; fi; }
trap cleanup EXIT
mkdir "$work/unit"
sed '/^@inc compiler$/d' "$root/mehc/build/driver/runtime_assembly_reachability.meh" > "$work/unit/reachability.meh"
printf '@mod mehc\n@inc strings\n' > "$work/unit/helpers.meh"
sed -n '/^fn assemblyTextExportedSymbols(/,/^}/p' "$root/mehc/build/driver/build_native_inputs.meh" | sed 's/syntax.StrHasPrefix/strings.HasPrefix/g' >> "$work/unit/helpers.meh"
sed -n '/^fn renamedRuntimeSymbol(/,/^}/p' "$root/mehc/build/driver/build_native_inputs.meh" >> "$work/unit/helpers.meh"
sed -n '/^fn nativeSourceKind(/,/^}/p' "$root/mehc/build/driver/build_tools.meh" >> "$work/unit/helpers.meh"
cp "$root/tests/toolchain/fixtures/runtime_assembly_dependencies.meh" "$work/unit/main.meh"
"$compiler" script --stdlib "${stdlib:-$root/stdlib}" "$root/tests/toolchain/localise_compiler_fixture.meh" "$work/unit"
if ! MEH_CACHE_DIR="$work/cache" "$compiler" build "$work/unit" --stdlib "$stdlib" --static-runtime --static-stdlib --force -o "$work/check" > "$work/build.log" 2>&1; then cat "$work/build.log" >&2; exit 1; fi
"$work/check"
mkdir "$work/owned"
printf '@inc os\nfn main() int64 { ret 0 }\n' > "$work/owned/main.meh"
targets="host ${MEH_TEST_CROSS_TARGETS:-}"
for target in $targets; do
	set --
	[ "$target" = host ] || set -- --target "$target"
	if ! env MEH_CACHE_DIR="$work/cache" "$compiler" build "$work/owned/main.meh" --stdlib "$stdlib" --static-runtime --static-stdlib --force "$@" -o "$work/owned/check" > "$work/owned/build.log" 2>&1; then cat "$work/owned/build.log" >&2; exit 1; fi
	[ "$target" != host ] || "$work/owned/check"
	printf 'Known stdlib assembly keeps its runtime dependency and symbol binding: %s\n' "$target"
done
