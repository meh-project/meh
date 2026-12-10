#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?fresh compiler required}
stdlib=${2:-$root/stdlib}
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-amd64-globals-layout.XXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir "$work/unit"
printf '@mod mehc\n@inc amd64obj\n@inc elfobj\n' > "$work/unit/image.meh"
sed -n '/^\/\/ Header fields/,$p' "$root/mehc/amd64/object/amd64_scalar_executable.meh" >> "$work/unit/image.meh"
cp "$root/tests/toolchain/fixtures/amd64_globals_layout.meh" "$work/unit/main.meh"
"$compiler" script --stdlib "${stdlib:-$root/stdlib}" "$root/tests/toolchain/localise_compiler_fixture.meh" "$work/unit"
if ! "$compiler" build "$work/unit" --stdlib "$stdlib" --static-runtime --static-stdlib -o "$work/check" > "$work/build.log" 2>&1; then cat "$work/build.log" >&2; exit 1; fi
"$work/check"
printf 'Native amd64 writable layout: relocation bounds, overflow and segment controls pass\n'
