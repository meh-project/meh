#!/bin/sh
# Run this integration layer with a compiler containing the harness repair.
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: harness_options_cli_test.sh COMPILER [STDLIB]}
stdlib=${2:-"$root/stdlib"}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
tmp=$(mktemp -d /tmp/meh-harness-options-cli.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Harness CLI artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
timeout=$(command -v gtimeout || command -v timeout)
# An explicitly supplied standard library is caller-frozen. Keep its path so
# repeated checks can reuse the compiler's validated runtime archive cache.
if [ "$#" -lt 2 ]; then
 cp -RL "$stdlib" "$tmp/stdlib"
 stdlib="$tmp/stdlib"
fi
mkdir -p "$tmp/tree/a_timeout" "$tmp/tree/b_remaining"
cat > "$tmp/suite.meh" <<'MEH'
@inc test
mut Calls:int64
fn testFresh(t:test.Tester) { t.expect(t.checks == 0, "fresh"); Calls += 1; println("CALL {}", Calls) }
fn testFailure(t:test.Tester) { t.expect(false, "one"); t.expect(false, "two") }
MEH
cat > "$tmp/bench.meh" <<'MEH'
@inc test/benchmark
fn benchCount(b:benchmark.Bench) { println("BENCH_RUN") }
MEH
cat > "$tmp/direct.meh" <<'MEH'
mut Calls:int64
fn main() { Calls += 1; println("DIRECT_RUN {}", Calls); exit(7) }
MEH
cat > "$tmp/tree/a_timeout/tests.meh" <<'MEH'
@inc test
fn testWait(t:test.Tester) { sleep(1500); t.expect(true, "eventually") }
MEH
cat > "$tmp/tree/b_remaining/tests.meh" <<'MEH'
@inc test
fn testRemaining(t:test.Tester) { println("REMAINING_SUITE"); t.expect(true, "remaining") }
MEH
export MEH_CACHE_DIR="${MEH_CACHE_DIR:-$tmp/cache}"
# The focused helper/generator tests check ownership with MEH_LEAK=1 on their
# small executables. Instrumenting the entire compiler here adds unrelated
# allocation-registry costs to these CLI dispatch and execution checks.
export MEH_LEAK=0
for backend in native llvm; do
 selection=; linker=--linker=mld
 if [ "$backend" = llvm ]; then selection=llvm; linker=; fi
 export MEH_BACKEND="$selection"
 # The external deadline is only a guard: all timeouts must be the CLI's124.
 # The first full static runtime compilation can be cold on each backend.
 "$timeout" -k 5 300 "$compiler" test "$tmp/suite.meh" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib $linker --run Fresh --count 3 -q > "$tmp/count.log" 2>&1
 grep -Fxq 'CALL 3' "$tmp/count.log"
 grep -Fxq 'ok: 3 tests passed' "$tmp/count.log"
 status=0
 "$timeout" -k 5 90 "$compiler" test "$tmp/suite.meh" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib $linker --run Failure --count 256 -q > "$tmp/fail.log" 2>&1 || status=$?
 [ "$status" = 255 ]
 grep -Fxq 'FAIL: 256 of 256 tests failed' "$tmp/fail.log"
 "$timeout" -k 5 90 "$compiler" bench "$tmp/bench.meh" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib $linker --count 3 > "$tmp/bench.log" 2>&1
 [ "$(grep -Fc BENCH_RUN "$tmp/bench.log")" = 3 ]
 status=0
 "$timeout" -k 5 90 "$compiler" test "$tmp/direct.meh" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib $linker --count 3 --timeout 3 -o "$tmp/direct" > "$tmp/direct.log" 2>&1 || status=$?
 [ "$status" = 7 ]
 [ "$(grep -Fxc 'DIRECT_RUN 1' "$tmp/direct.log")" = 3 ]
 status=0
 "$timeout" -k 5 90 "$compiler" run "$tmp/direct.meh" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib $linker -o "$tmp/ordinary" > "$tmp/ordinary.log" 2>&1 || status=$?
 [ "$status" = 7 ]
 [ "$(grep -Fxc 'DIRECT_RUN 1' "$tmp/ordinary.log")" = 1 ]
 status=0
 "$timeout" -k 5 90 "$compiler" test "$tmp/tree/a_timeout/tests.meh" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib $linker --timeout 1 > "$tmp/timeout.log" 2>&1 || status=$?
 [ "$status" = 124 ]
 grep -Fq 'execution timed out' "$tmp/timeout.log"
 status=0
 "$timeout" -k 5 120 "$compiler" test "$tmp/tree" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib $linker --timeout 1 > "$tmp/tree.log" 2>&1 || status=$?
 [ "$status" = 1 ]
 grep -Fq 'execution timed out' "$tmp/tree.log"
 grep -Fxq REMAINING_SUITE "$tmp/tree.log"
 rm -f "$tmp/direct" "$tmp/ordinary"
 printf 'Harness CLI: %s passed (count, bench, direct-main, ordinary run, timeout, tree continuation)\n' "$backend"
done
