#!/bin/sh
set -euo pipefail

root="$(cd "$(dirname "$0")/../.." && pwd)"
compiler="${1:-mehc}"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
stage1=false
if [ "$compiler" = ../meh-bootstrap/build/standalone-v0/mehc ] || [ "$compiler" = "${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/build/standalone-v0/mehc" ]; then
	stage1=true
fi
arena_only=${MEH_ARENA_ONLY:-}
artifact_dir=${MEH_ARENA_REPORT_DIR:-}
arena_timeout=${MEH_ARENA_TIMEOUT:-60}
case "$arena_only" in
	''|stress|stats|private|undersized|constrained|debug|opt0|opt3) ;;
	*) echo "coroutine arena stress: unsupported MEH_ARENA_ONLY=$arena_only" >&2; exit 2 ;;
esac
case "$arena_timeout" in
	''|*[!0-9]*|0) echo "coroutine arena stress: MEH_ARENA_TIMEOUT must be a positive integer" >&2; exit 2 ;;
esac
if [ -n "$artifact_dir" ]; then
	mkdir -p "$artifact_dir"
	chmod 700 "$artifact_dir"
fi

copy_artifact()
{
	source="$1"
	destination="$2"
	[ -n "$artifact_dir" ] || return 0
	if [ -e "$source" ]; then
		cp "$source" "$artifact_dir/$destination"
		chmod 600 "$artifact_dir/$destination"
	fi
}

build()
{
	local output="$1"
	shift
	if $stage1; then
		MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
			MEH_CACHE_DIR="$tmp/cache-$output" "$compiler" build \
			"$root/tests/concurrency/coro_arena_stress.meh" -o "$tmp/$output" \
			--runtime full --stdlib "$root/stdlib" --force "$@" >/dev/null
		return
	fi
	env -u MEH_RUNTIME -u MEH_RUNTIME_LIB  \
		MEH_CACHE_DIR="$tmp/cache-$output" "$compiler" build \
		"$root/tests/concurrency/coro_arena_stress.meh" -o "$tmp/$output" \
		--runtime full --stdlib "$root/stdlib" --force "$@" >/dev/null
}

capture_build()
{
	name="$1"
	shift
	[ -n "$artifact_dir" ] || return 0
	copy_artifact "$tmp/$name" "$name.bin"
	if $stage1; then
		MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
			MEH_CACHE_DIR="$tmp/ir-cache-$name" "$compiler" emit-ir \
			"$root/tests/concurrency/coro_arena_stress.meh" \
			--runtime full --stdlib "$root/stdlib" -o "$tmp/$name.ll" --force "$@" \
			>/dev/null 2>"$tmp/$name.ir.err" || true
	else
		env -u MEH_RUNTIME -u MEH_RUNTIME_LIB \
			MEH_CACHE_DIR="$tmp/ir-cache-$name" "$compiler" emit-ir \
			"$root/tests/concurrency/coro_arena_stress.meh" \
			--runtime full --stdlib "$root/stdlib" -o "$tmp/$name.ll" --force "$@" \
			>/dev/null 2>"$tmp/$name.ir.err" || true
	fi
	copy_artifact "$tmp/$name.ll" "$name.ll"
	copy_artifact "$tmp/$name.ir.err" "$name.ir.stderr"
	if command -v llvm-nm >/dev/null 2>&1; then
		llvm-nm -a "$tmp/$name" >"$tmp/$name.symbols" 2>&1 || true
	elif command -v nm >/dev/null 2>&1; then
		nm -an "$tmp/$name" >"$tmp/$name.symbols" 2>&1 || true
	fi
	copy_artifact "$tmp/$name.symbols" "$name.symbols"
}

capture_lldb()
{
	name="$1"
	pid="$2"
	file="$tmp/$name.lldb"
	lldb_bin=$(command -v lldb || true)
	if [ -z "$lldb_bin" ] && [ -x /usr/local/llvm23/bin/lldb ]; then
		lldb_bin=/usr/local/llvm23/bin/lldb
	fi
	[ -n "$lldb_bin" ] || return 0
	if [ -n "$pid" ]; then
		"$lldb_bin" --batch -p "$pid" \
			-o 'thread backtrace all' \
			-o 'register read x0 x1 x2 x3 x19 x20 x28 x29 x30 sp pc' \
			-o detach -o quit >"$file" 2>&1 || true
	else
		"$lldb_bin" --batch -o run -o 'thread backtrace all' \
			-o 'register read x0 x1 x2 x3 x19 x20 x28 x29 x30 sp pc' \
			-o quit -- "$tmp/$name" >"$file" 2>&1 || true
	fi
	copy_artifact "$file" "$name.lldb"
}

run_case()
{
	local name="$1"
	local binary="$2"
	shift 2
	echo "coroutine arena stress: running $name" >&2
	output="$tmp/$name.out"
	err="$tmp/$name.err"
	status=0
	pid=""
	timed_out=false
	lldb_probed=false
	env MEHPROCS=4 "$@" "$tmp/$binary" >"$output" 2>"$err" &
	pid=$!
	remaining="$arena_timeout"
	while kill -0 "$pid" 2>/dev/null; do
		if [ "$remaining" -eq 5 ] && ! $lldb_probed && [ -n "$artifact_dir" ]; then
			capture_lldb "$name" "$pid"
			lldb_probed=true
		fi
		if [ "$remaining" -le 0 ]; then
			timed_out=true
			if [ ! -s "$tmp/$name.lldb" ]; then capture_lldb "$name" "$pid"; fi
			kill -TERM "$pid" 2>/dev/null || true
			sleep 1
			kill -KILL "$pid" 2>/dev/null || true
			break
		fi
		sleep 1
		remaining=$((remaining - 1))
	done
	wait "$pid" 2>/dev/null || status=$?
	if $timed_out; then status=124; fi
	copy_artifact "$output" "$name.stdout"
	copy_artifact "$err" "$name.stderr"
	if [ "$status" -ne 0 ]; then
		echo "coroutine arena stress: $name exited with status $status" >&2
		if ! $timed_out && [ "$name" = opt0 ]; then capture_lldb "$name" ""; fi
		[ -f "$tmp/$name.lldb" ] && cat "$tmp/$name.lldb" >&2
		cat "$output" >&2
		cat "$err" >&2
		exit "$status"
	fi
	grep -q '^coroutine arena stress ok$' "$output"
}

stat_value()
{
	key="$1"
	sed -n "s/.*$key=\\([^ ]*\\).*/\\1/p" "$tmp/stats.err" | tail -n 1
}

require_positive()
{
	key="$1"
	value="$(stat_value "$key")"
	[ -n "$value" ] && [ "$value" -gt 0 ] || {
		echo "coroutine arena stress: expected $key to be positive" >&2
		cat "$tmp/stats.err" >&2
		exit 1
	}
}

run_stats_case()
{
	build stress-stats --static-runtime --static-stdlib
	capture_build stress-stats --static-runtime --static-stdlib
	run_case stats stress-stats MEH_CORO_STATS=1
	grep -q '^meh coro stats:' "$tmp/stats.err"
	require_positive workers
	require_positive slab_local_hits
	require_positive lock_acquisitions
	[ "$(stat_value arena_taken)" = "$(stat_value arena_released)" ]
	[ "$(stat_value arena_in_use)" = "0" ]
	[ "$(stat_value recycle_global)" -le 1024 ]
	require_positive recycle_cached
}

if [ -n "$arena_only" ]; then
	case "$arena_only" in
		stress) build stress; capture_build stress; run_case stress stress MEHPROCS=1 MEH_ARENA_STRESS_BURSTS=0 ;;
		stats) run_stats_case ;;
		private) build stress; capture_build stress; run_case private stress MEH_ARENA=0 ;;
		undersized) build stress; capture_build stress; run_case undersized stress MEH_ARENA_SIZE=1280 ;;
		constrained) build stress; capture_build stress; run_case constrained stress MEHPROCS=2 MEH_STACK_SIZE=262144 MEH_STACK_LIMIT=1048576 ;;
		debug) build debug --debug-info; capture_build debug --debug-info; run_case debug debug MEHPROCS=2 ;;
		opt0)
			if $stage1; then build opt0 -O0; capture_build opt0 -O0; else build opt0 -O none; capture_build opt0 -O none; fi
			run_case opt0 opt0 MEHPROCS=2 MEH_ARENA_STRESS_BURSTS=0
			run_case opt0-private opt0 MEHPROCS=2 MEH_ARENA=0 MEH_ARENA_STRESS_BURSTS=0
			;;
		opt3)
			if $stage1; then build opt3 -O3; capture_build opt3 -O3; else build opt3 -O aggressive; capture_build opt3 -O aggressive; fi
			run_case opt3 opt3 MEHPROCS=2
			;;
	esac
	echo "coroutine arena stress: ok"
	exit 0
fi

build stress
capture_build stress
run_case single stress MEHPROCS=1
run_case dual stress MEHPROCS=2
run_case quad stress MEHPROCS=4
run_case compact stress MEHPROCS=4 MEH_ARENA_SIZE=3584
run_stats_case
run_case private stress MEH_ARENA=0
run_case undersized stress MEH_ARENA_SIZE=1280
run_case constrained stress MEHPROCS=2 MEH_STACK_SIZE=262144 MEH_STACK_LIMIT=1048576

if $stage1; then
	build debug --debug-info
	capture_build debug --debug-info
	build opt0 -O0
	capture_build opt0 -O0
	build opt3 -O3
	capture_build opt3 -O3
else
	build debug --debug-info
	capture_build debug --debug-info
	build opt0 -O none
	capture_build opt0 -O none
	build opt3 -O aggressive
	capture_build opt3 -O aggressive
fi
run_case debug debug MEHPROCS=2
run_case opt0 opt0 MEHPROCS=2
run_case opt0-private opt0 MEHPROCS=2 MEH_ARENA=0
run_case opt3 opt3 MEHPROCS=2

echo "coroutine arena stress: ok"
