#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:-${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/build/standalone-v0/mehc}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-stage1-forward-return.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
export MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp"
export MEH_CACHE_DIR="$tmp/cache"
fail() { echo "stage1_forward_return_test: $*" >&2; exit 1; }
printf 'stage1 forwarded returns ok\n' > "$tmp/expected"
for mode in normal address; do
	set --
	if [ "$mode" = address ]; then set -- --asan; fi
	if ! "$compiler" build "$root/tests/toolchain/stage1_forward_return.meh" --stdlib "$root/stdlib" \
		"$@" --force -o "$tmp/program" > "$tmp/build.log" 2>&1; then
		cat "$tmp/build.log" >&2; fail "$mode build failed"
	fi
	if ! ASAN_OPTIONS=halt_on_error=1 "$tmp/program" > "$tmp/stdout" 2> "$tmp/stderr"; then
		cat "$tmp/stdout" "$tmp/stderr" >&2; fail "$mode execution failed"
	fi
	cmp "$tmp/expected" "$tmp/stdout" || fail "$mode output mismatch"
	[ ! -s "$tmp/stderr" ] || { cat "$tmp/stderr" >&2; fail "$mode unexpected stderr"; }
done

# Module calls must retain their visibility and argument validation.
mkdir "$tmp/values"
printf '%s\n' '@mod values' 'fn Pair(value:int64) string, bool { ret value.str(), true }' \
	'fn hidden() string, bool { ret "hidden", true }' > "$tmp/values/values.meh"
cat > "$tmp/module.meh" <<'MEH'
@inc ./values
fn relay() string, bool { ret values.Pair(7) }
fn main() { text, ok = relay(); if !ok or text != "7" { exit(1) } }
MEH
if ! "$compiler" build "$tmp/module.meh" --stdlib "$root/stdlib" --force -o "$tmp/module" > "$tmp/build.log" 2>&1; then
	cat "$tmp/build.log" >&2; fail 'module forwarding build failed'
fi
"$tmp/module" || fail 'module forwarding execution failed'

reject()
{
	name=$1
	source=$2
	expected=$3
	printf '%s\n' "$source" > "$tmp/$name.meh"
	if "$compiler" check "$tmp/$name.meh" --stdlib "$root/stdlib" > "$tmp/reject.log" 2>&1; then
		fail "accepted $name"
	fi
	grep -Eq "$name.meh:[0-9]+:[0-9]+: error:.*$expected" "$tmp/reject.log" || {
		cat "$tmp/reject.log" >&2; fail "$name diagnostic mismatch"
	}
}
reject arity 'fn pair() int64, bool { ret 1, true }
fn bad() int64, bool, string { ret pair() }
fn main() {}' 'returns 2 values'
reject types 'fn pair() string, bool { ret "a", true }
fn bad() int64, bool { ret pair() }
fn main() {}' 'return value 1 must be int64'
reject arguments 'fn pair(value:int64) string, bool { ret "a", true }
fn bad() string, bool { ret pair("bad") }
fn main() {}' 'requires int64'
reject scalar 'fn pair() int64, bool { ret 1, true }
fn bad() int64 { ret pair() }
fn main() {}' 'returns 2 values'
reject private '@inc ./values
fn bad() string, bool { ret values.hidden() }
fn main() {}' 'private'
reject module_argument '@inc ./values
fn bad() string, bool { ret values.Pair("bad") }
fn main() {}' 'requires int64'
reject borrowed 'class Item {}
fn borrowed(value:borrow[Item]) borrow(value) Item, int64 { ret value, 1 }
fn bad(value:borrow[Item]) Item, int64 { ret borrowed(value) }
fn main() {}' 'borrowed value cannot escape'
echo 'stage1_forward_return_test: ok'
