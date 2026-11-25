#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:-${MEH_COMPILER:-$root/mehc/mehc}}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-script-interpreter.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "script interpreter: $*" >&2
	exit 1
}

[ -x "$compiler" ] || fail "compiler not found: $compiler"

"$compiler" script --stdlib "$root/stdlib" "$root/tests/script/defer_bindings.meh" > "$tmp/defer.out" 2> "$tmp/defer.err" || {
	cat "$tmp/defer.err" >&2
	fail "deferred bindings fixture failed"
}
cmp "$root/tests/script/defer_bindings.expected" "$tmp/defer.out" || fail "deferred binding values differ"
test ! -s "$tmp/defer.err" || fail "deferred bindings emitted a diagnostic"

"$compiler" script --stdlib "$root/stdlib" "$root/tests/toolchain/fixtures/nil_list_defaults/main.meh" > "$tmp/nil-lists.out" 2> "$tmp/nil-lists.err" || {
	cat "$tmp/nil-lists.err" >&2
	fail "nil list defaults fixture failed"
}
printf 'nil list defaults passed\n' | cmp - "$tmp/nil-lists.out" || fail "nil list defaults differ"
test ! -s "$tmp/nil-lists.err" || fail "nil list defaults emitted a diagnostic"

"$compiler" script --stdlib "$root/stdlib" "$root/tests/lang/evaluation_order.meh" > "$tmp/order.out" 2> "$tmp/order.err" || {
	cat "$tmp/order.out" "$tmp/order.err" >&2
	fail "evaluation order fixture failed"
}
printf 'evaluation order ok\n' | cmp - "$tmp/order.out" || fail "evaluation order output differs"
test ! -s "$tmp/order.err" || fail "evaluation order emitted a diagnostic"

"$compiler" script --stdlib "$root/stdlib" "$root/tests/toolchain/fixtures/map_defaults/main.meh" > "$tmp/map-defaults.out" 2> "$tmp/map-defaults.err" || {
	cat "$tmp/map-defaults.err" >&2
	fail "map defaults fixture failed"
}
printf 'map defaults passed\n' | cmp - "$tmp/map-defaults.out" || fail "map defaults differ"
test ! -s "$tmp/map-defaults.err" || fail "map defaults emitted a diagnostic"

MEH_CACHE_DIR="$tmp/language-cache" "$compiler" script --stdlib "$root/stdlib" "$root/tests/script/language.meh" >"$tmp/language.out" 2>"$tmp/language.err" || {
	cat "$tmp/language.err" >&2
	fail "language fixture failed"
}
grep -Fxq 'runes 65 233 38634 128578 10 27 92' "$tmp/language.out" || fail "rune literal decoding failed"
grep -Fxq 'label named' "$tmp/language.out" || fail "interface type match failed"
grep -Fxq '10 7 120 7 seven 5 5' "$tmp/language.out" || fail "function-value output failed"
grep -Fxq 'slices 2 2 4 mode 1' "$tmp/language.out" || fail "slice output failed"
grep -Fxq 'tag named' "$tmp/language.out" || fail "match expression type pattern failed"
grep -Fxq 'err boom' "$tmp/language.out" || fail "two-slot error binding failed"
grep -Fxq 'result 8' "$tmp/language.out" || fail "result match expression failed"
grep -Fxq 'wild other' "$tmp/language.out" || fail "expression wildcard failed"
grep -Fxq 'stmt wild' "$tmp/language.out" || fail "statement ? wildcard failed"
grep -Fxq 'cleanup' "$tmp/language.out" || fail "defer output failed"

"$compiler" script --stdlib "$root/stdlib" "$root/tests/toolchain/fixtures/rune_values/main.meh" > "$tmp/runes.out" 2> "$tmp/runes.err" || {
	cat "$tmp/runes.err" >&2
	fail "escaped rune fixture failed"
}
grep -Fxq 'rune values 39 34 92 27 10 233 38634 128578' "$tmp/runes.out" || fail "escaped rune values differ"

cat > "$tmp/constants.meh" <<'EOF'
const Count:int64 = 3
const Message:string = "ready"
println("constants {} {}", Count, Message)
EOF
"$compiler" script --stdlib "$root/stdlib" "$tmp/constants.meh" > "$tmp/constants.out" 2> "$tmp/constants.err" || {
	cat "$tmp/constants.err" >&2
	fail "top-level constants failed"
}
grep -Fxq 'constants 3 ready' "$tmp/constants.out" || fail "top-level constant values differ"

"$compiler" script --stdlib "$root/stdlib" "$root/tests/script/constant_bindings/main.meh" > "$tmp/dependencies.out" 2> "$tmp/dependencies.err" || {
	cat "$tmp/dependencies.err" >&2
	fail "constant dependencies failed"
}
grep -Fxq 'dependencies root root imported other imported' "$tmp/dependencies.out" || fail "constant module or dependency resolution differs"
grep -Fxq 'shadow local' "$tmp/dependencies.out" || fail "local object did not shadow module"
grep -Fxq 'joined other!' "$tmp/dependencies.out" || fail "allocated constant dependency differs"

"$compiler" script --stdlib "$root/stdlib" "$root/tests/script/function_bindings.meh" > "$tmp/scopes.out" 2> "$tmp/scopes.err" || {
	cat "$tmp/scopes.err" >&2
	fail "function scopes failed"
}
grep -Fxq 'scopes function function captured caller' "$tmp/scopes.out" || fail "function scopes or captures differ"

"$compiler" script --stdlib "$root/stdlib" "$root/tests/script/numeric_parsing.meh" > "$tmp/numeric.out" 2> "$tmp/numeric.err" || {
	cat "$tmp/numeric.err" >&2
	fail "numeric parsing failed"
}
cmp "$root/tests/script/numeric_parsing.expected" "$tmp/numeric.out" || fail "numeric values or validation flags differ"

"$compiler" script --stdlib "$root/stdlib" "$root/tests/script/numeric_conversions.meh" > "$tmp/conversions.out" 2> "$tmp/conversions.err" || {
	cat "$tmp/conversions.err" >&2
	fail "numeric conversion or cursor fixture failed"
}
grep -Fxq 'numeric conversions and cursor bytes: ok' "$tmp/conversions.out" || fail "numeric conversion output differs"

"$compiler" script --stdlib "$root/stdlib" "$root/tests/script/float_literals.meh" > "$tmp/floats.out" 2> "$tmp/floats.err" || {
	cat "$tmp/floats.err" >&2
	fail "floating literals failed"
}
grep -Fxq 'floats true true true true true true true true' "$tmp/floats.out" || fail "floating literal rounding differs"

"$compiler" script --stdlib "$root/stdlib" "$root/tests/script/uuid_bytes.meh" > "$tmp/uuid.out" 2> "$tmp/uuid.err" || {
	cat "$tmp/uuid.err" >&2
	fail "UUID bytes fixture failed"
}
grep -Fxq 'UUID bytes: ok' "$tmp/uuid.out" || fail "UUID byte contents differ"

MEH_CACHE_DIR="$tmp/client-cache" "$compiler" script --stdlib "$root/stdlib" "$root/tests/script/client_network.meh" >"$tmp/client.out" 2>"$tmp/client.err" || {
	cat "$tmp/client.err" >&2
	fail "client fixture failed"
}
grep -Fxq 'script clients: ok' "$tmp/client.out" || fail "client fixture output failed"

if MEH_CACHE_DIR="$tmp/rejections-cache" "$compiler" script --stdlib "$root/stdlib" "$root/tests/script/host_rejections.meh" >"$tmp/rejections.out" 2>"$tmp/rejections.err"; then
	fail "client-only rejection fixture was accepted"
fi
grep -Eq 'unavailable in the trusted script host|unavailable in script mode' "$tmp/rejections.err" || {
	cat "$tmp/rejections.err" >&2
	fail "rejection diagnostics were not stable"
}

printf 'fn main() { _ = rawAlloc(8) }\n' > "$tmp/raw.meh"
if "$compiler" script --stdlib "$root/stdlib" "$tmp/raw.meh" > "$tmp/raw.out" 2> "$tmp/raw.err"; then
	fail "raw allocation was accepted"
fi
grep -Eq 'raw operations are unavailable in script mode|raw memory operations require an unsafe function' "$tmp/raw.err" || { cat "$tmp/raw.err" >&2; fail "raw-memory restriction diagnostic missing"; }

printf 'fn main() { data = bytes(1); data[1] = byte(7) }\n' > "$tmp/byte-bounds.meh"
if "$compiler" script --stdlib "$root/stdlib" "$tmp/byte-bounds.meh" > "$tmp/byte-bounds.out" 2> "$tmp/byte-bounds.err"; then
	fail "out-of-range byte assignment was accepted"
fi
grep -Fq 'script byte index is out of range' "$tmp/byte-bounds.err" || fail "byte assignment bounds diagnostic missing"

# Plans and after hooks reuse analysis through a separate interpreter entry.
# Reuse the numeric controls rather than maintain a second set of examples.
mkdir "$tmp/plan"
{
	printf '@inc mehk\n@inc os\n'
	sed '/^fn main()/,$d' "$root/tests/script/numeric_parsing.meh"
	cat <<'MEH'
fn verifyAssignments()
{
	if !tupleNumericAssignments() or !tupleStoreShapes(false) or !tupleStoreShapes(true) { exit(73) }
}
fn targets()
{
	verifyAssignments()
	p=mehk.Project("example.test/typed-assignment")
	b=p.Binary("probe"); b.Source("main.meh")
	mehk.AddProject(p)
}
fn configure() { verifyAssignments() }
fn after()
{
	verifyAssignments()
	path,_=os.Getenv("MEH_ASSIGNMENT_MARKER")
	if os.Writefile(path,"ok")!=nil { exit(74) }
}
MEH
} > "$tmp/plan/mehkfile"
printf 'fn main() int64 { ret 17 }\n' > "$tmp/plan/main.meh"
MEH_ASSIGNMENT_MARKER="$tmp/plan/marker" MEH_CACHE_DIR="$tmp/plan-cache" "$compiler" build "$tmp/plan" --stdlib "$root/stdlib" --runtime none --static-runtime --static-stdlib --force > "$tmp/plan.log" 2>&1 || {
	cat "$tmp/plan.log" >&2
	fail "declarative assignment context failed"
}
test "$(cat "$tmp/plan/marker")" = ok || fail "after hook did not use its analysed assignment types"

echo "script interpreter: ok"
