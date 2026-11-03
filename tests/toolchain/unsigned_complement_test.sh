#!/usr/bin/env bash
set -euo pipefail
compiler=${1:?compiler path required}
stdlib=${2:?standard library path required}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-unsigned-complement.XXXXXX")
cleanup() {
	status=$?
	if (( status == 0 )); then rm -rf "$tmp"; else printf 'complement test artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
timeout_bin=$(command -v gtimeout || command -v timeout)
for backend in '' llvm; do
	name=${backend:-native}
	MEH_BACKEND=$backend MEH_CACHE_DIR="$tmp/cache" "$timeout_bin" -k 5 180 "$compiler" build \
		"$root/tests/toolchain/fixtures/unsigned_complement.meh" --stdlib "$stdlib" --static-runtime --static-stdlib \
		-o "$tmp/$name" --force > "$tmp/$name.log" 2>&1 || { cat "$tmp/$name.log" >&2; exit 1; }
	"$timeout_bin" -k 5 10 "$tmp/$name"
done
printf 'unsigned complement: comparison, formatting, shift and division pass\n'
