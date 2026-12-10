#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?fresh compiler required}; stdlib=${2:?frozen standard library required}; receipts=${3:-}
temporary_root=${TMPDIR:-"$root/.bench-work"}
mkdir -p "$temporary_root"
tmp=$(mktemp -d "$temporary_root/meh-shared-finalisation.XXXXXX")
cache=${MEH_CACHE_DIR:-"$tmp/cache"}
cleanup() {
	status=$?
	if [ -n "$receipts" ]; then mkdir -p "$receipts"; for file in "$tmp"/*.log "$tmp"/*.sha256; do [ ! -f "$file" ] || cp "$file" "$receipts/"; done; fi
	if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Shared finalisation artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/unit"
cp "$root/tests/toolchain/fixtures/shared_library_finalisation_unit.meh" "$tmp/unit/main.meh"
{ printf '@mod mehc\n'; sed -n '/^fn linkSharedLibrary(/,/^}/p' "$root/mehc/build/publication/build_library_publication.meh"; sed -n '/^fn omitLocalSymbols(/,/^}/p; /^fn shouldStrip(/,/^}/p' "$root/mehc/build/driver/build_tools.meh"; } | sed -e 's/targetimage.LinkedImageMatchesTarget(/linkedImageMatchesTarget(/g' -e 's/os.Mkdirall(/Mkdirall(/g' -e 's/os.PathJoin(/PathJoin(/g' -e 's/os.Base(/Base(/g' -e 's/os.Remove(/Remove(/g' > "$tmp/unit/actual.meh"
"$compiler" script --stdlib "${stdlib:-$root/stdlib}" "$root/tests/toolchain/localise_compiler_fixture.meh" "$tmp/unit"
find "$tmp/unit" "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" "$0" "$root/tests/toolchain/fixtures/shared_library_finalisation_unit.meh" >> "$tmp/frozen.sha256"
limit=$(command -v gtimeout || command -v timeout)
MEH_BACKEND= MEH_CACHE_DIR="$cache" "$limit" -k 5 90 "$compiler" build "$tmp/unit" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --linker=mld -o "$tmp/test" > "$tmp/build.log" 2>&1 || { cat "$tmp/build.log" >&2; exit 1; }
MEH_LEAK=1 "$limit" -k 2 20 "$tmp/test" > "$tmp/run.log" 2>&1 || { cat "$tmp/run.log" >&2; exit 1; }
cat "$tmp/run.log"
grep -Fxq 'ok shared library finalisation (32 checks)' "$tmp/run.log"
grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/run.log"
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
