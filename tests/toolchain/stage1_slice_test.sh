#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:-${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/build/standalone-v0/mehc}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-stage1-slice.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
export MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp"
export MEH_CACHE_DIR="$tmp/cache"
fail() { echo "stage1_slice_test: $*" >&2; exit 1; }
printf 'stage1 slices ok\n' > "$tmp/expected"
for mode in normal address; do
	set --
	if [ "$mode" = address ]; then set -- --asan; fi
	if ! "$compiler" build "$root/tests/toolchain/stage1_slice.meh" --stdlib "$root/stdlib" \
		"$@" --force -o "$tmp/program" > "$tmp/build.log" 2>&1; then
		cat "$tmp/build.log" >&2; fail "$mode build failed"
	fi
	if ! ASAN_OPTIONS=halt_on_error=1 "$tmp/program" > "$tmp/stdout" 2> "$tmp/stderr"; then
		cat "$tmp/stdout" "$tmp/stderr" >&2; fail "$mode execution failed"
	fi
	cmp "$tmp/expected" "$tmp/stdout" || fail "$mode output mismatch"
	[ ! -s "$tmp/stderr" ] || { cat "$tmp/stderr" >&2; fail "$mode unexpected stderr"; }
done
for body in 's = "abc"; _ = s["a":]' 's = "abc"; _ = s[0:1.5]' 'xs = [1, 2]; _ = xs[0:true]' 'n = 1; _ = n[0:]'; do
	printf 'fn main() { %s }\n' "$body" > "$tmp/reject.meh"
	if "$compiler" check "$tmp/reject.meh" --stdlib "$root/stdlib" > "$tmp/reject.log" 2>&1; then
		fail "accepted invalid slice: $body"
	fi
	grep -Eq 'reject.meh:[0-9]+:[0-9]+: error:' "$tmp/reject.log" || { cat "$tmp/reject.log" >&2; fail 'missing source-labelled slice diagnostic'; }
done
# A colon also introduces typed map lookups; keep that syntax working.
cat > "$tmp/map.meh" <<'MEH'
fn main()
{
	values = map[string]any{"n":int64(7)}
	n, ok = values["n":int64]
	if !ok or n != 7 { exit(1) }
}
MEH
"$compiler" check "$tmp/map.meh" --stdlib "$root/stdlib" > "$tmp/map.log" 2>&1 || {
	cat "$tmp/map.log" >&2; fail 'typed map lookup regressed'
}
echo 'stage1_slice_test: ok'
