#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
exec sh "$root/tests/arm64/families_test.sh" "${1:-$root/mehc/mehc}" branches
