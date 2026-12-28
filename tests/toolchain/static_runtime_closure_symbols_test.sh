#!/usr/bin/env bash
set -euo pipefail
compiler=${1:?compiler path required}
stdlib=${2:?standard library path required}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-static-closures.XXXXXX")
cleanup() {
	status=$?
	if (( status == 0 )); then rm -rf "$tmp"; else printf 'static closure test artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
timeout_bin=$(command -v gtimeout || command -v timeout)
cat > "$tmp/main.meh" <<'MEH'
fn increment(value:int64) int64 { ret value + 1 }
fn main() int64
{
	captured:int64 = 40
	closure = fn (value:int64) int64 { ret captured + value }
	reference:fn (int64) int64 = increment
	if closure(2) != 42 or reference(41) != 42 { ret 1 }
	println("static closures ok")
	ret 0
}
MEH
printf 'static closures ok\n' > "$tmp/expected"
MEH_CACHE_DIR="$tmp/cache" "$timeout_bin" -k 5 180 "$compiler" build "$tmp/main.meh" \
	--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib -O balanced \
	-o "$tmp/direct" --force > "$tmp/direct.log" 2>&1 || { cat "$tmp/direct.log" >&2; exit 1; }
"$timeout_bin" -k 5 10 "$tmp/direct" > "$tmp/stdout" 2> "$tmp/stderr"
cmp "$tmp/expected" "$tmp/stdout"
[[ ! -s $tmp/stderr ]]
printf 'static closure symbols: private lambda/function adapters link and run\n'
