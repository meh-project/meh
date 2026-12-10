#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?compiler path required}; stdlib=${2:?frozen standard library required}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-driver-plan-unit.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Driver plan artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/unit"
cp "$root/tests/toolchain/fixtures/darwin_driver_plan/main.meh" "$tmp/unit/main.meh"
sed -e '/^fn darwinDriverArguments(/,$d' -e '/^@inc macholink$/d' -e '/^@inc os$/d' "$root/mehc/platform/link/darwin_driver_plan.meh" > "$tmp/unit/plan.meh"
sed -n '/^fn applyDarwinDriverPlan(/,/^}/p' "$root/mehc/platform/link/darwin_driver_plan.meh" >> "$tmp/unit/plan.meh"
"$compiler" script --stdlib "${stdlib:-$root/stdlib}" "$root/tests/toolchain/localise_compiler_fixture.meh" "$tmp/unit"
find "$tmp/unit" "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" >> "$tmp/frozen.sha256"
limit=$(command -v gtimeout || command -v timeout)
unset MEH_LEAK
for backend in native llvm; do
 selection=; linker=mld
 if [ "$backend" = llvm ]; then selection=llvm; linker=/usr/bin/ld; fi
 MEH_BACKEND="$selection" MEH_CACHE_DIR="$tmp/cache" "$limit" -k 5 90 "$compiler" build "$tmp/unit" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --linker "$linker" --force -o "$tmp/test" > "$tmp/$backend.build.log" 2>&1 || { cat "$tmp/$backend.build.log" >&2; exit 1; }
 MEH_LEAK=1 "$limit" -k 2 20 "$tmp/test" > "$tmp/$backend.run.log" 2>&1 || { cat "$tmp/$backend.run.log" >&2; exit 1; }
 cat "$tmp/$backend.run.log"
 grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/$backend.run.log"
done
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
