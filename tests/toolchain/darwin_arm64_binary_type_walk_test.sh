#!/bin/bash
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
[[ $(uname -s) == Darwin && $(uname -m) == arm64 ]] || exit 0
compiler=${1:?compiler executable required}
stdlib=${2:?standard library directory required}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
timeout=$(command -v gtimeout || command -v timeout)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-binary-type-walk.XXXXXX")
cleanup() {
	if [[ $? == 0 ]]; then rm -rf "$tmp"
	else echo "binary type walk evidence: $tmp" >&2; fi
}
trap cleanup EXIT
printf 'binary type walks ok\n' > "$tmp/expected.stdout"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"
for backend in llvm darwin-arm64; do
	if ! env MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/cache-$backend" MEHPROCS=1 \
		"$timeout" -k 2 90 "$compiler" build "$root/tests/toolchain/fixtures/binary_type_walk/main.meh" \
		--stdlib "$stdlib" --workers=1 --runtime full --static-runtime --static-stdlib --force \
		-o "$tmp/$backend" > "$tmp/$backend.build.log" 2>&1; then
		cat "$tmp/$backend.build.log" >&2; exit 1
	fi
	if ! env MEH_LEAK=1 MEHPROCS=1 "$timeout" -k 2 10 "$tmp/$backend" \
		> "$tmp/$backend.stdout" 2> "$tmp/$backend.stderr"; then
		cat "$tmp/$backend.stdout" "$tmp/$backend.stderr" >&2; exit 1
	fi
	cmp "$tmp/expected.stdout" "$tmp/$backend.stdout"
	cmp "$tmp/expected.stderr" "$tmp/$backend.stderr"
done
echo 'Binary type walks: left/right integer chains, mixed floats, ordered calls and strings match LLVM'
