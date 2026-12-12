#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
seed=${1:-${MEH_STAGE1:-${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/mehc}}
case "$seed" in
	/*) ;;
	*/*) seed=$(CDPATH= cd -- "$(dirname -- "$seed")" && pwd)/$(basename -- "$seed") ;;
esac
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-memory.XXXXXX")
cleanup()
{
	if [ -n "${MEH_MEMORY_REPORT_DIR:-}" ]; then
		mkdir -p "$MEH_MEMORY_REPORT_DIR"
		cp "$tmp"/*.log "$MEH_MEMORY_REPORT_DIR"/ 2>/dev/null || true
	fi
	rm -rf "$tmp"
}
trap cleanup EXIT HUP INT TERM

fail()
{
	echo "memory suite: $*" >&2
	exit 1
}

[ -x "$seed" ] || fail "compiler not found: $seed"
. "$root/scripts/bootstrap-lib.sh"
seed_args=$(meh_compiler_build_args "$seed")
compiler="$seed"
if [ "$(basename "$(dirname "$seed")")" = "standalone-v0" ]; then
	MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
		MEH_CACHE_DIR="$tmp/seed-cache" "$seed" build $seed_args "$root/mehc" \
			--stdlib "$root/stdlib" -o "$tmp/mehc" --force >/dev/null || fail "could not build self-hosted compiler"
	compiler="$tmp/mehc"
fi

shared_cache=${MEH_CACHE_DIR:-$tmp/cache}
mkdir -p "$shared_cache"

run_fixture()
{
	name=$1
	fixture=$2
	expected_leaks=${3:-0}
	log="$tmp/$name.log"
	if ! env -u MEH_RUNTIME -u MEH_RUNTIME_LIB  \
		MEH_CACHE_DIR="$shared_cache" "$compiler" run --static-runtime --static-stdlib --stdlib "$root/stdlib" --leakcheck \
			"$fixture" -o "$tmp/$name" >"$log" 2>&1; then
		cat "$log" >&2
		fail "$name failed"
	fi
	grep -q "^meh leak report: $expected_leaks object(s) never freed" "$log" || {
		cat "$log" >&2
		fail "$name leak count changed"
	}
}

check_fixture()
{
	name=$1
	fixture=$2
	env -u MEH_RUNTIME -u MEH_RUNTIME_LIB  \
		MEH_CACHE_DIR="$shared_cache" "$compiler" check --stdlib "$root/stdlib" "$fixture" >"$tmp/$name.log" 2>&1 || {
		cat "$tmp/$name.log" >&2
		fail "$name failed to check"
	}
}

# Pre-warm the shared static runtime cache once before fanning out.
run_fixture leakmatrix "$root/tests/memory/leakmatrix.meh" 0

pids=""
spawn_bg()
{
	"$@" &
	pids="$pids $!"
}

spawn_bg run_fixture scoped-coroutine "$root/tests/memory/scoped_coroutine.meh"
spawn_bg run_fixture lifetime-edges "$root/tests/memory/lifetime_edges.meh"
spawn_bg run_fixture deinit-methods "$root/tests/memory/deinit_methods.meh"
spawn_bg run_fixture buffer "$root/tests/memory/buffer_test.meh"
spawn_bg run_fixture buffer-freeze "$root/tests/memory/buffer_freeze_ownership.meh"
spawn_bg run_fixture ownership-transfers "$root/tests/memory/ownership_transfers.meh"
spawn_bg run_fixture detached-task "$root/tests/memory/detach.meh"
spawn_bg run_fixture early-return "$root/tests/memory/early_return.meh"
spawn_bg check_fixture pool-block "$root/tests/memory/pool_block.meh"
spawn_bg check_fixture named-pool "$root/tests/memory/named_pool.meh"
spawn_bg check_fixture detached-shared "$root/tests/memory/detached_shared_reference.meh"

metrics_log="$tmp/runtime-metrics.log"
run_metrics()
{
	if ! env -u MEH_RUNTIME -u MEH_RUNTIME_LIB  \
		MEH_MEMORY_STATS=1 MEH_CACHE_DIR="$shared_cache" \
		"$compiler" run --static-runtime --static-stdlib --stdlib "$root/stdlib" --leakcheck --runtime full "$root/tests/memory/runtime_metrics.meh" \
		-o "$tmp/runtime-metrics" >"$metrics_log" 2>&1; then
		cat "$metrics_log" >&2
		fail "runtime metrics failed"
	fi
}
spawn_bg run_metrics

failed_bg=0
for pid in $pids; do
	if ! wait "$pid"; then
		failed_bg=1
	fi
done
[ "$failed_bg" = 0 ] || exit 1
grep -q '^runtime metrics ok$' "$metrics_log"
grep -q '^meh leak report: 0 object(s) never freed' "$metrics_log"
stats=$(grep '^meh memory stats:' "$metrics_log" | tail -n 1 || true)
[ -n "$stats" ] || { cat "$metrics_log" >&2; fail "memory stats missing"; }

stat_value()
{
	printf '%s\n' "$stats" | sed -n "s/.*$1=\\([^ ]*\\).*/\\1/p"
}

require_positive()
{
	value=$(stat_value "$1")
	[ -n "$value" ] && [ "$value" -gt 0 ] || fail "expected $1 to be positive"
}

require_equal()
{
	left=$(stat_value "$1")
	right=$(stat_value "$2")
	[ "$left" = "$right" ] || fail "expected $1=$left to match $2=$right"
}

require_positive raw_allocs
require_positive raw_frees
require_positive reuse_hits
require_positive direct_maps
require_positive direct_unmaps
require_positive retains
require_positive releases
require_positive destroys

"$root/tests/toolchain/reject_corpus_test.sh" "$compiler"
"$root/tests/toolchain/filewatcher_test.sh" "$compiler"
"$root/tests/toolchain/detach_sibling_test.sh" "$compiler" "$root/stdlib"
"$root/tests/toolchain/signal_lifecycle_test.sh" "$compiler"
MEH="$compiler" "$root/tests/concurrency/detach_scope_test.sh"
"$root/tests/concurrency/coro_arena_stress_test.sh" "$compiler"
echo "memory suite: ok"
