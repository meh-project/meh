#!/bin/sh
set -eu
compiler=${1:?compiler executable required}
stdlib=${2:?standard library directory required}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
timeout_bin=$(command -v gtimeout || command -v timeout)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-cancellation-arity.XXXXXX")
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$tmp"; else echo "Cancellation arity artefacts: $tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/unit"
sed '/^@inc compiler$/d' "$root/mehc/arm64/runtime/tasks/arm64_cancellation_frame_bound.meh" > "$tmp/unit/bound.meh"
sed -e 's/^@mod compiler$/@mod mehc/' "$root/mehc/compiler/assignment_values.meh" > "$tmp/unit/assignments.meh"
printf '@mod mehc\n' > "$tmp/unit/extern.meh"
sed -n '/^fn arm64CExtern(/,/^}/p' "$root/mehc/arm64/abi/arm64_c_extern.meh" >> "$tmp/unit/extern.meh"
cp "$root/tests/toolchain/fixtures/arm64_cancellation_arity_unit.meh" "$tmp/unit/main.meh"
printf 'cancellation arity bounds ok\n' > "$tmp/expected"
"$compiler" script --stdlib "${stdlib:-$root/stdlib}" "$root/tests/toolchain/localise_compiler_fixture.meh" "$tmp/unit"
for backend in '' llvm; do
	if ! MEH_BACKEND="$backend" MEH_CACHE_DIR="$tmp/cache" "$timeout_bin" -k 5 90 "$compiler" build "$tmp/unit" --stdlib "$stdlib" --static-runtime --static-stdlib --force -o "$tmp/probe" > "$tmp/build.log" 2>&1; then cat "$tmp/build.log"; exit 1; fi
	"$timeout_bin" -k 5 15 "$tmp/probe" > "$tmp/actual"
	cmp "$tmp/expected" "$tmp/actual"
done
echo 'Cancellation arity: scalar, managed, unresolved, shadowed and nested call bounds passed'
