#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: cache_foreign_inputs_test.sh COMPILER FROZEN_STDLIB [CACHE_DIR] [RECEIPT_DIR]}
stdlib=${2:?frozen standard library required}
cache=${3:-}
receipts=${4:-}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-cache-foreign.XXXXXX")
cleanup() {
	status=$?
	if [ -n "$receipts" ]; then mkdir -p "$receipts"; for f in "$tmp"/*.log "$tmp"/*.sha256; do [ ! -f "$f" ] || cp "$f" "$receipts/"; done; fi
	if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Foreign cache artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/unit"
cp "$root/tests/toolchain/fixtures/cache_foreign_inputs.meh" "$tmp/unit/main.meh"
sed -e 's/@mod mehc/@mod main/' -e '/^@inc compiler$/d' "$root/mehc/build/cache/build_cache_foreign.meh" > "$tmp/unit/actual.meh"
{ printf '@mod main\n'; sed -n '/^class AssemblyDirective$/,/^}/p' "$root/mehc/compiler/a_types.meh"; } > "$tmp/unit/asset.meh"
sed 's/^@mod compiler$/@mod main/' "$root/mehc/compiler/source_inputs.meh" > "$tmp/unit/source_inputs.meh"
{ printf '@mod main\n@inc os\nextend class SourceInputs\n{\n'; sed -n '/^	fn observeDiscovery(/,/^	}/p; /^	fn recordDiscovery(/,/^	}/p; /^	fn sourceBinding(/,/^	}/p' "$root/mehc/compiler/source_discovery.meh"; printf '}\n'; } > "$tmp/unit/bindings.meh"
{ printf '@mod main\n@inc os\n@inc nativeasm\n@inc strings\n'; sed -n '/^fn captureOwnedAssembly(/,/^}/p' "$root/mehc/build/driver/build_source_assets.meh"; } > "$tmp/unit/capture.meh"
"$compiler" script --stdlib "${stdlib:-$root/stdlib}" "$root/tests/toolchain/localise_compiler_fixture.meh" "$tmp/unit"
shasum -a 256 "$tmp/unit/"*.meh > "$tmp/source.sha256"
[ -n "$cache" ] || cache="$tmp/cache"
limit=$(command -v gtimeout || command -v timeout)
unset MEH_LEAK
for backend in ${MEH_CACHE_FOREIGN_BACKENDS:-native llvm}; do
	selection=; linker=--linker=mld
	if [ "$backend" = llvm ]; then selection=llvm; linker=; fi
	MEH_BACKEND="$selection" MEH_CACHE_DIR="$cache" "$limit" -k 5 90 "$compiler" build "$tmp/unit" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib $linker -o "$tmp/check" > "$tmp/$backend.build.log" 2>&1 || { cat "$tmp/$backend.build.log" >&2; exit 1; }
	mkdir "$tmp/files-$backend"
	MEH_LEAK=1 "$limit" -k 2 15 "$tmp/check" "$tmp/files-$backend" "$stdlib" > "$tmp/$backend.run.log" 2>&1 || { cat "$tmp/$backend.run.log" >&2; exit 1; }
	cat "$tmp/$backend.run.log"
	grep -Fxq 'ok foreign cache inputs (44 checks)' "$tmp/$backend.run.log"
	grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/$backend.run.log"
	rm "$tmp/check"
done
