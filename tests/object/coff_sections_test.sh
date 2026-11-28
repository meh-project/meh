#!/bin/sh
set -eu
compiler=${1:?usage: coff_sections_test.sh COMPILER FROZEN_STDLIB [RECEIPTS]}
stdlib=${2:?frozen standard library required}
receipts=${3:-}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
temporary_root=${TMPDIR:-"$root/.bench-work"}
mkdir -p "$temporary_root"
tmp=$(mktemp -d "$temporary_root/meh-coff-sections.XXXXXX")
cleanup() {
 status=$?
 if [ -n "$receipts" ]; then mkdir -p "$receipts"; for file in "$tmp"/*.log "$tmp"/*.sha256; do [ ! -f "$file" ] || cp "$file" "$receipts/"; done; fi
 if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'COFF section artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/unit" "$tmp/data"
cp "$root/tests/object/coff_sections.meh" "$tmp/unit/main.meh"
cp -R "$stdlib" "$tmp/stdlib"
cp "$root/stdlib/object/coff.meh" "$tmp/stdlib/object/coff.meh"
cp "$root/stdlib/object/object.meh" "$tmp/stdlib/object/object.meh"
cc=$(command -v clang)
lld_link=$(sh "$root/scripts/llvm-tool.sh" lld-link)
for target in x86_64 aarch64 i686; do
 "$cc" --target="$target-pc-windows-msvc" -c "$root/tests/object/coff_sections_reference.c" -o "$tmp/data/$target.obj" > "$tmp/$target.reference.log" 2>&1 || { cat "$tmp/$target.reference.log" >&2; exit 1; }
done
"$lld_link" /dll /noentry "/out:$tmp/data/reference.dll" "$tmp/data/x86_64.obj" > "$tmp/pe.reference.log" 2>&1 || { cat "$tmp/pe.reference.log" >&2; exit 1; }
find "$tmp/unit" "$tmp/stdlib" "$tmp/data" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" "$0" "$root/stdlib/object/coff.meh" "$root/stdlib/object/object.meh" "$root/tests/object/coff_sections.meh" "$root/tests/object/coff_sections_reference.c" "$root/scripts/llvm-tool.sh" >> "$tmp/frozen.sha256"
limit=$(command -v gtimeout || command -v timeout)
unset MEH_LEAK MEH_MEMORY_STATS MEH_CORO_STATS MEH_PROFILE_OUTPUT MEH_CORO_TRACE_OUTPUT
MEH_BACKEND= MEH_CACHE_DIR="$tmp/cache" "$limit" -k 5 90 "$compiler" build "$tmp/unit" --stdlib "$tmp/stdlib" --runtime full --static-runtime --static-stdlib --linker=mld -o "$tmp/check" > "$tmp/build.log" 2>&1 || { cat "$tmp/build.log" >&2; exit 1; }
MEH_LEAK=1 "$limit" -k 2 20 "$tmp/check" "$tmp/data" > "$tmp/run.log" 2>&1 || { cat "$tmp/run.log" >&2; exit 1; }
cat "$tmp/run.log"
grep -Fxq 'ok COFF and PE sections (55 checks)' "$tmp/run.log"
grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/run.log"
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
