#!/usr/bin/env bash
set -euo pipefail
compiler=${1:?compiler path required}
stdlib=${2:?standard library path required}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-call-contract.XXXXXX")
trap 'status=$?; if ((status == 0)); then rm -rf "$tmp"; else echo "call contract artefacts: $tmp" >&2; fi' EXIT
mkdir "$tmp/unit"
cp "$root"/mehc/*.meh "$tmp/unit/"
cp -R "$root/mehc/asm" "$root/mehc/compiler" "$root/mehc/script" "$root/mehc/script-lib" "$root/mehc/mehkfile" "$tmp/unit/"
cp "$root/tests/toolchain/fixtures/arm64_call_contract_unit.meh" "$tmp/unit/main.meh"
timeout_bin=$(command -v gtimeout || command -v timeout)
for backend in '' llvm; do
	MEH_BACKEND=$backend MEH_CACHE_DIR="$tmp/cache" "$timeout_bin" -k 5 600 "$compiler" build "$tmp/unit" --stdlib "$stdlib" --static-runtime --static-stdlib -Obalanced --force -o "$tmp/test" > "$tmp/build.log" 2>&1 || { cat "$tmp/build.log" >&2; exit 1; }
	"$timeout_bin" -k 5 30 "$tmp/test"
done
