#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
. "$root/scripts/bench-lib.sh"
bench_require_root "$root"
compiler=${1:?usage: field_compound_test.sh COMPILER [--runtime-only]}
runtime_only=${2:-}
case "$runtime_only" in ''|--runtime-only) ;; *) echo 'expected --runtime-only' >&2; exit 1 ;; esac
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-field-compound.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
export MEH_CACHE_DIR="$tmp/cache"
case "$(uname -s):$(uname -m)" in
	Darwin:arm64|Darwin:aarch64) backends='darwin-arm64 llvm' ;;
	*) backends=llvm ;;
esac

fail()
{
	echo "field_compound_test: $*" >&2
	exit 1
}

printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"
for backend in $backends; do
for mode in normal address; do
	set --
	if [ "$mode" = address ]; then set -- --sanitize=address; fi
	for fixture in field_compound map_compound_assignments indexed_string_compound; do
	case "$fixture" in
	field_compound) source="$root/tests/toolchain/field_compound.meh"; expected='field compounds ok' ;;
	map_compound_assignments) source="$MEH_BENCH_ROOT/darwin-arm64/map_compound_assignments.meh"; expected='map compound assignments ok' ;;
	indexed_string_compound) source="$root/tests/toolchain/indexed_string_compound.meh"; expected='indexed string compounds ok' ;;
	esac
	printf '%s\n' "$expected" > "$tmp/expected.stdout"
	if ! MEH_BACKEND="${backend#darwin-arm64}" "$compiler" build "$source" --stdlib "$root/stdlib" \
		--runtime full --static-runtime --static-stdlib \
		"$@" --force -o "$tmp/program" > "$tmp/build.log" 2>&1; then
		cat "$tmp/build.log" >&2
		fail "$fixture $backend $mode build failed"
	fi
	if MEH_LEAK=1 ASAN_OPTIONS=halt_on_error=1 "$tmp/program" > "$tmp/stdout" 2> "$tmp/stderr"; then :
	else
		code=$?
		cat "$tmp/stdout" "$tmp/stderr" >&2
		fail "$fixture $backend $mode exited $code"
	fi
	cmp "$tmp/expected.stdout" "$tmp/stdout" || fail "$mode output mismatch"
	cmp "$tmp/expected.stderr" "$tmp/stderr" || { cat "$tmp/stderr" >&2; fail "$mode unexpected stderr"; }
done
done
done

# Numeric field dispatch must retain the existing runtime guards.
ulimit -c 0
for operation in divide remainder overflow; do
	case "$operation" in
	divide) body='b.n = 10; b.n /= 0'; message='division by zero' ;;
	remainder) body='b.n = 10; b.n %= 0'; message='division by zero' ;;
	overflow) body='b.n = 9223372036854775807; b.n *= 2'; message='overflow' ;;
	esac
	printf 'class Box { n:int64 }\nfn main() { b = new Box; %s }\n' "$body" > "$tmp/$operation.meh"
	if ! "$compiler" build "$tmp/$operation.meh" --stdlib "$root/stdlib" --sanitize=undefined \
		--runtime full --static-runtime --static-stdlib \
		--force -o "$tmp/guard" > "$tmp/build.log" 2>&1; then
		cat "$tmp/build.log" >&2
		fail "$operation guard build failed"
	fi
	if "$tmp/guard" > "$tmp/stdout" 2> "$tmp/stderr"; then
		fail "$operation guard did not trap"
	fi
	grep -q "$message" "$tmp/stderr" || { cat "$tmp/stderr" >&2; fail "$operation guard diagnostic mismatch"; }
done

if [ "$runtime_only" = --runtime-only ]; then
	echo 'field_compound_test: runtime and sanitizer cases ok'
	exit 0
fi

reject()
{
	name=$1
	body=$2
	expected=$3
	cat > "$tmp/$name.meh" <<'MEH'
struct Record { n:int64 }
class Box { n:int64; s:string; f:float64; u:byte }
fn record() Record { ret new Record{n:1} }
fn view(value:Box) borrow(value) Box { ret value }
MEH
	printf 'fn main() { %s }\n' "$body" >> "$tmp/$name.meh"
	if "$compiler" check "$tmp/$name.meh" --stdlib "$root/stdlib" > "$tmp/reject.log" 2>&1; then
		fail "accepted $name"
	fi
	if ! grep -Eq "$name.meh:[0-9]+:[0-9]+: error:.*$expected" "$tmp/reject.log"; then
		cat "$tmp/reject.log" >&2
		fail "$name diagnostic mismatch"
	fi
}
reject literal '1 += 2' 'unsupported assignment target'
reject expression '(1 + 2) += 3' 'unsupported assignment target'
reject literal_assignment '1 = 2' 'unsupported assignment target'
reject expression_assignment '(1 + 2) = 3' 'unsupported assignment target'
reject call_assignment 'record() = new Record{n:2}' 'unsupported assignment target'
reject grouped_constant_assignment 'const n = 1; (n) = 2' 'constant'
reject grouped_function_assignment '(record) = record' 'unsupported assignment target'
reject grouped_builtin_assignment '(argv) = list("x")' 'unsupported assignment target'
reject grouped_string_element 's = "abc"; (s[0]) = 98' 'cannot assign to a string element'
reject index_string_operand 'xs = ["a"]; xs[0] += 1' 'string compound assignment requires'
reject index_string_subtract 'xs = ["a"]; xs[0] -= "b"' 'string compound assignment requires'
reject list_float_index 'xs = [1]; xs[0.5] += 1' 'list index must be an integer'
reject string_float_index 's = "abc"; value = s[0.5]' 'string index must be an integer'
reject string_element 's = "abc"; s[0] += 1' 'cannot assign to a string element'
reject string_element_assignment 's = "abc"; s[0] = 98' 'cannot assign to a string element'
reject map_string_operand 'm = map[string]string{}; m["x"] += 1' 'string compound assignment requires'
reject map_string_subtract 'm = map[string]string{}; m["x"] -= "b"' 'string compound assignment requires'
reject temporary_record 'record().n += 1' 'unsupported assignment target'
reject temporary_record_assignment 'record().n = 2' 'unsupported assignment target'
reject unknown 'b = new Box; b.missing += 1' 'unknown field'
reject numeric_operand 'b = new Box; b.n += "x"' 'requires a numeric value'
reject narrow_operand 'b = new Box; b.u += 300' 'cannot assign'
reject string_operand 'b = new Box; b.s += 1' 'string compound assignment requires'
reject string_subtract 'b = new Box; b.s -= "x"' 'string compound assignment requires'
reject float_modulo 'b = new Box; b.f %= 2.0' 'remainder|modulo|%'
reject float_bitwise 'b = new Box; b.f &= 2' 'bitwise'
reject float_rhs_bitwise 'b = new Box; b.n <<= 2.0' 'bitwise'
reject constant 'const n = 1; n += 2' 'constant'
reject constant_string 'const text = "a"; text += "b"' 'constant'
reject constant_record 'const r = new Record{n:1}; r.n += 2' 'constant'
reject constant_record_assignment 'const r = new Record{n:1}; r.n = 2' 'constant'
reject borrowed 'b = new Box; borrowed = view(b); b.n += 1; println(borrowed.n)' 'while it is borrowed'
reject string_variable_operand 's = "a"; s += 1' 'string compound assignment requires'
reject string_variable_subtract 's = "a"; s -= "b"' 'string compound assignment requires'

echo 'field_compound_test: ok'
