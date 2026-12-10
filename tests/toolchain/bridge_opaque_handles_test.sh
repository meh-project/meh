#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: bridge_opaque_handles_test.sh COMPILER STDLIB}
stdlib=${2:?usage: bridge_opaque_handles_test.sh COMPILER STDLIB}
timeout=$(command -v gtimeout || command -v timeout)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-bridge-handles.XXXXXX")
cleanup() { result=$?; if [ "$result" = 0 ]; then rm -rf "$tmp"; else printf 'Bridge handle artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/unit"
cp "$root/tests/toolchain/fixtures/bridge_opaque_handles.meh" "$tmp/unit/main.meh"
cp "$root/mehc/compiler/bridge.meh" "$tmp/bridge-source.meh"
printf '@mod compiler\nextend class IrGen\n{\n' > "$tmp/unit/actual.meh"
for method in bridgeScalarC bridgeFieldType bridgeStorageType bridgePlainStructUsable bridgeStructTypedef bridgeExternStructsFrom bridgeExternPrototypes; do
	sed -n "/^\tfn $method(/,/^\t}/p" "$tmp/bridge-source.meh" >> "$tmp/unit/actual.meh"
done
printf '}\n' >> "$tmp/unit/actual.meh"
"$compiler" script --stdlib "${stdlib:-$root/stdlib}" "$root/tests/toolchain/localise_compiler_fixture.meh" "$tmp/unit"
find "$tmp/unit" "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" "$tmp/bridge-source.meh" >> "$tmp/frozen.sha256"
if ! MEH_CACHE_DIR="$tmp/cache" "$timeout" -k 5 120 "$compiler" build "$tmp/unit/main.meh" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --force -o "$tmp/program" > "$tmp/build.log" 2>&1; then cat "$tmp/build.log" >&2; exit 1; fi
if ! MEH_LEAK=1 "$timeout" -k 2 15 "$tmp/program" > "$tmp/stdout" 2> "$tmp/stderr"; then cat "$tmp/stdout" "$tmp/stderr" >&2; exit 1; fi
grep -Fxq 'Opaque C handle declarations passed' "$tmp/stdout"
grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/stderr"
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
