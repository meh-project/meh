#!/usr/bin/env bash
set -euo pipefail
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
exec bash "$root/tests/gzip/helper_test.sh" "${1:?compiler path required}" inflate_copy "${2:-$root/stdlib}"
