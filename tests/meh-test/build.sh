#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
meh=${MEH:-${1:-$root/mehc/mehc}}
output=${2:?usage: build.sh [mehc] OUTPUT}

[ -x "$meh" ] || { echo "error: mehc not found at $meh" >&2; exit 1; }
"$meh" build "$root/tests/meh-test" -o "$output" --force >/dev/null
