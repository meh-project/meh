#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:-${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/build/standalone-v0/mehc}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-stage1-semantics.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
export MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp"
export MEH_CACHE_DIR="$tmp/cache"
fail() { echo "stage1_remaining_semantics_test: $*" >&2; exit 1; }
printf 'stage1 remaining semantics ok\n' > "$tmp/expected"
for mode in normal address; do
	set --
	if [ "$mode" = address ]; then set -- --asan; fi
	if ! "$compiler" build "$root/tests/toolchain/stage1_remaining_semantics.meh" --stdlib "$root/stdlib" \
		"$@" --force -o "$tmp/program" > "$tmp/build.log" 2>&1; then
		cat "$tmp/build.log" >&2; fail "$mode build failed"
	fi
	if ! ASAN_OPTIONS=halt_on_error=1 "$tmp/program" > "$tmp/stdout" 2> "$tmp/stderr"; then
		cat "$tmp/stdout" "$tmp/stderr" >&2; fail "$mode execution failed"
	fi
	cmp "$tmp/expected" "$tmp/stdout" || fail "$mode output mismatch"
	[ ! -s "$tmp/stderr" ] || { cat "$tmp/stderr" >&2; fail "$mode unexpected stderr"; }
done
reject()
{
	name=$1; source=$2; expected=$3
	printf '%s\n' "$source" > "$tmp/$name.meh"
	if "$compiler" check "$tmp/$name.meh" --stdlib "$root/stdlib" > "$tmp/reject.log" 2>&1; then fail "accepted $name"; fi
	grep -Eq "$name.meh:[0-9]+:[0-9]+: error:.*$expected" "$tmp/reject.log" || {
		cat "$tmp/reject.log" >&2; fail "$name diagnostic mismatch"
	}
}
reject branch_missing 'fn missing(flag:bool) int64 { if flag { item = 1 }; ret item }
fn main() {}' 'unknown variable'
reject branch_type 'fn invalid(flag:bool) { if flag { item = 1 } else { item = "x" }; println(item) }
fn main() {}' 'unknown variable'
reject shift_float 'fn main() { _ = uint64(1) << 2.0 }' 'bitwise operators require integer operands'
reject mixed_arithmetic 'fn invalid(value:int64) { _ = uint64(1) + value }
fn main() {}' 'cannot mix signed and unsigned'
reject index_type 'fn main() { values = [1]; values[0.5] += 1 }' 'list index must be an integer'
reject map_value 'fn main() { values = map[string]bool{"a":true}; values["a"] += 1 }' 'numeric list element or map value'
reject map_key 'fn main() { values = new(map[string]int64); values[1] += 1 }' 'map key requires string'
reject map_operand 'fn main() { values = new(map[string]int64); values["a"] += "x" }' 'numeric'
reject map_float_bitwise 'fn main() { values = new(map[string]float64); values["a"] &= 1 }' 'bitwise operators require integer'
reject index_string 'fn main() { values = ["a"]; values[0] += "b" }' 'numeric list element'
reject nil_integer 'fn main() { value:int64 = nil; println(value) }' 'cannot initialise'
# Index compounds must keep bounds and division guards.
ulimit -c 0
for operation in bounds divide map_divide; do
	case "$operation" in
	bounds) body='values = [1]; values[1] += 2'; message='out of range' ;;
	divide) body='values = [1]; values[0] /= 0'; message='division by zero' ;;
	map_divide) body='values = new(map[string]int64); values["a"] /= 0'; message='division by zero' ;;
	esac
	printf 'fn main() { %s }\n' "$body" > "$tmp/$operation.meh"
	if ! "$compiler" build "$tmp/$operation.meh" --stdlib "$root/stdlib" --ubsan --force -o "$tmp/guard" > "$tmp/build.log" 2>&1; then
		cat "$tmp/build.log" >&2; fail "$operation guard build failed"
	fi
	if "$tmp/guard" > "$tmp/stdout" 2> "$tmp/stderr"; then fail "$operation guard did not trap"; fi
	grep -q "$message" "$tmp/stderr" || { cat "$tmp/stderr" >&2; fail "$operation guard diagnostic mismatch"; }
done
echo 'stage1_remaining_semantics_test: ok'
