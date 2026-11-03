#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
seed=${1:-${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/build/standalone-v0/mehc}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-recursive-harness.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "recursive_harness: $*" >&2
	exit 1
}

MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
	MEH_CACHE_DIR="$tmp/seed-cache" "$seed" build "$root/mehc" \
	--stdlib "$root/stdlib" -o "$tmp/mehc" --force >/dev/null || fail "could not build self-hosted compiler"

mkdir -p "$tmp/tree/suite" "$tmp/tree/nested/bench" "$tmp/tree/application" \
	"$tmp/tree/build" "$tmp/tree/.meh"

printf '%s\n' 'fn helperValue() int64 { ret 42 }' >"$tmp/tree/suite/helpers.meh"
printf '%s\n' '@inc test' \
	'fn testRecursive(t:test.Tester) { t.equal(helperValue(), 42, "recursive suite") }' \
	>"$tmp/tree/suite/checks.meh"
printf '%s\n' '@inc benchmark' \
	'fn benchRecursive(b:benchmark.Bench) { println("recursive benchmark ran") }' \
	>"$tmp/tree/nested/bench/workload.meh"
printf '%s\n' 'fn main() { println("application main ran") }' \
	>"$tmp/tree/application/main.meh"
printf '%s\n' '@inc test' \
	'fn testGenerated(t:test.Tester) { t.expect(false, "generated directory ran") }' \
	>"$tmp/tree/build/generated.meh"
printf '%s\n' '@inc test' \
	'fn testCached(t:test.Tester) { t.expect(false, "cache directory ran") }' \
	>"$tmp/tree/build/cached.meh"

MEH_CACHE_DIR="$tmp/cache" "$tmp/mehc" test "$tmp/tree" \
	>"$tmp/test.log" 2>&1 || { cat "$tmp/test.log" >&2; fail "recursive test failed"; }
grep -q '^ok testRecursive' "$tmp/test.log" || fail "nested ordinary files were not merged"
! grep -q 'application main ran\|generated directory ran\|cache directory ran' "$tmp/test.log" || \
	fail "an application or excluded directory was executed"

MEH_CACHE_DIR="$tmp/cache" "$tmp/mehc" bench "$tmp/tree" \
	>"$tmp/bench.log" 2>&1 || { cat "$tmp/bench.log" >&2; fail "recursive bench failed"; }
grep -q '^recursive benchmark ran$' "$tmp/bench.log" || fail "nested benchmark was not run"

MEH_CACHE_DIR="$tmp/cache" "$tmp/mehc" test \
	--run Recursive "$tmp/tree" >"$tmp/filter.log" 2>&1 || fail "filtered recursive test failed"
grep -q '^ok testRecursive' "$tmp/filter.log" || fail "recursive filter missed its test"

MEH_CACHE_DIR="$tmp/cache" "$tmp/mehc" test \
	"$tmp/tree/application/main.meh" >"$tmp/direct.log" 2>&1 || fail "direct main fallback failed"
grep -q '^application main ran$' "$tmp/direct.log" || fail "direct main fallback did not run"

mkdir -p "$tmp/empty" "$tmp/mixed" "$tmp/with-main"
printf '%s\n' 'fn main() {}' >"$tmp/empty/main.meh"
if  MEH_CACHE_DIR="$tmp/cache" "$tmp/mehc" test "$tmp/empty" \
	>"$tmp/empty.log" 2>&1; then fail "empty suite tree succeeded"; fi
grep -q 'no test suites found' "$tmp/empty.log" || fail "missing no-suite diagnostic"

printf '%s\n' '@mod first' '@inc test' \
	'fn testMixed(t:test.Tester) { t.expect(true, "first") }' >"$tmp/mixed/one.meh"
printf '%s\n' '@mod second' 'fn helper() {}' >"$tmp/mixed/two.meh"
if  MEH_CACHE_DIR="$tmp/cache" "$tmp/mehc" test "$tmp/mixed" \
	>"$tmp/mixed.log" 2>&1; then fail "mixed module declarations succeeded"; fi
grep -q 'file declares @mod' "$tmp/mixed.log" || fail "missing module diagnostic"

printf '%s\n' '@inc test' 'fn main() {}' \
	'fn testMain(t:test.Tester) { t.expect(true, "main") }' >"$tmp/with-main/both.meh"
if  MEH_CACHE_DIR="$tmp/cache" "$tmp/mehc" test "$tmp/with-main" \
	>"$tmp/main.log" 2>&1; then fail "suite with main succeeded"; fi
grep -q 'also declares main' "$tmp/main.log" || fail "missing suite-main diagnostic"

mkdir -p "$tmp/continue/a-fail" "$tmp/continue/b-pass"
printf '%s\n' '@inc test' \
	'fn testFailure(t:test.Tester) { t.expect(false, "deliberate") }' \
	>"$tmp/continue/a-fail/check.meh"
printf '%s\n' '@inc test' \
	'fn testAfterFailure(t:test.Tester) { t.expect(true, "continued") }' \
	>"$tmp/continue/b-pass/check.meh"
if  MEH_CACHE_DIR="$tmp/cache" "$tmp/mehc" test "$tmp/continue" \
	>"$tmp/continue.log" 2>&1; then fail "failing suite tree succeeded"; fi
grep -q '^ok testAfterFailure' "$tmp/continue.log" || fail "tree stopped after one failed suite"

echo "recursive harness: ok"
