#!/bin/sh
set -eu
compiler=${1:?supply compiler}
root=$(cd "$(dirname "$0")/../.." && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-harness-metrics.XXXXXX")
trap 'rm -rf "$work"' EXIT
suite="$root/tests/toolchain/fixtures/harness-metrics"
"$compiler" test --static --stdlib "$root/stdlib" --allocations --coverage "$work/coverage" "$suite"
jq -e '(.schema=="meh-coverage/v1") and ([.functions[]|select(.name=="main.Checked")|.calls]==["2"]) and ([.functions[]|select(.name=="main.Untouched")|.calls]==["0"])' "$work/coverage" >/dev/null
cat > "$work/bad.meh" <<'MEH'
@inc test
@unsafe
fn allocOne() { p = rawAlloc(1); rawFree(p) }
fn testBudget(t:test.Tester) { t.allocations("one exceeds zero", 0, 0, allocOne) }
fn testSeed(t:test.Tester) { test.Property(t, "known failure", 3, fn (x:int64) bool { ret x != 48271 }) }
MEH
for args in '--seed 1' '--replay 48271'; do
 if "$compiler" test --static --stdlib "$root/stdlib" --allocations $args "$work/bad.meh" >"$work/log" 2>&1; then exit 1; fi
 grep -F '1 allocations, 1 bytes' "$work/log" >/dev/null
 grep -F 'replay with --replay 48271' "$work/log" >/dev/null
done
mkdir "$work/bench"
cat > "$work/bench/bench.meh" <<'MEH'
@inc test/benchmark
fn benchCalls(b:benchmark.Bench) { println("sample") }
MEH
"$compiler" bench --static --stdlib "$root/stdlib" --count 8 --observations "$work/samples" "$work/bench"
jq -se 'length==8 and all(.[]; .benchmark=="benchCalls" and .step=="total" and (.ns|tonumber)>=0)' "$work/samples" >/dev/null
for f in before after; do
 awk -v f="$f" 'BEGIN {for(i=0;i<15;i++){printf "{\"benchmark\":\"b\",\"step\":\"noisy\",\"ns\":\"%d\"}\n", (i%3)*25+1; printf "{\"benchmark\":\"b\",\"step\":\"fast\",\"ns\":\"%d\"}\n", (f=="before"?100:1)}}' >"$work/$f"
done
"$compiler" bench compare "$work/before" "$work/after" | jq -e '([.[]|select(.step=="noisy")|.result]==["inconclusive"]) and ([.[]|select(.step=="fast")|.result]==["faster"])' >/dev/null
echo 'harness_metrics_test: ok'
