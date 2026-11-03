#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
. "$root/scripts/bench-lib.sh"
bench_require_root "$root"
mehc=${MEHC:-$root/mehc/mehc}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-coro-profile-smoke.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

. "$root/tests/object/inspector.sh"
build_object_inspector "$root" "$tmp" "$mehc"

fail()
{
	echo "coro_profile_smoke: $*" >&2
	exit 1
}

[ -x "$mehc" ] || fail "compiler not found: $mehc"

# The profiler-pruning implementation is self-hosted. CTest supplies stage 1
# as its seed, so build one temporary stage-2 compiler before exercising it.
if ! "$mehc" script-lib --help >/dev/null 2>&1; then
	MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
		MEH_CACHE_DIR="$tmp/bootstrap-cache" "$mehc" build "$root/mehc" \
			-o "$tmp/mehc" --force >"$tmp/bootstrap-output" 2>"$tmp/bootstrap-error" || {
			cat "$tmp/bootstrap-error" >&2
			fail "could not build stage2 compiler"
		}
	mehc="$tmp/mehc"
fi

MEH_CACHE_DIR="$tmp/cache" "$mehc" build \
	"$MEH_BENCH_ROOT/coro/meh/spawnburst.meh" -o "$tmp/spawnburst-default" --force >/dev/null ||
	fail "could not build default smoke workload"
object_symbols=$("$object_inspector" "$tmp/spawnburst-default") || exit 1
if printf '%s\n' "$object_symbols" | grep -Eq 'meh_profile_(install|disable)|[[:space:]]_?dladdr$'; then
	fail "default coroutine build retained profiler hooks"
fi
if strings "$tmp/spawnburst-default" | grep -Eq 'MEH_(PROFILE|CORO_TRACE|CORO_STATS|MEMORY_STATS|LEAK)|meh (profiler|coro stats|memory stats|leak report)'; then
	fail "default coroutine build retained diagnostic telemetry text"
fi

MEH_CACHE_DIR="$tmp/cache" "$mehc" build --runtime full \
	"$MEH_BENCH_ROOT/coro/meh/spawnburst.meh" -o "$tmp/spawnburst" --force >/dev/null ||
	fail "could not build profiling smoke workload"

# Dormant race declarations must not pull ThreadSanitizer into either mode.
# Inspect undefined symbols as well as loader dependencies: static sanitizer
# runtimes need not appear in the latter.
for binary in "$tmp/spawnburst-default" "$tmp/spawnburst"
do
	"$object_inspector" -u "$binary" >"$tmp/undefined"
	if grep -qi 'tsan' "$tmp/undefined"; then
		fail "ordinary coroutine build retained ThreadSanitizer references"
	fi
	case $(uname -s) in
		Darwin) otool -L "$binary" >"$tmp/dependencies" ;;
		*) ldd "$binary" >"$tmp/dependencies" ;;
	esac
	if grep -qi 'tsan' "$tmp/dependencies"; then
		fail "ordinary coroutine build links ThreadSanitizer"
	fi
done

MEH_CACHE_DIR="$tmp/cache" "$mehc" build --runtime full \
	"$MEH_BENCH_ROOT/coro/meh/spawnburst.meh" -o "$tmp/spawnburst-symbols" \
	--profile-symbols --force >/dev/null || fail "could not build symbolised workload"
object_symbols=$("$object_inspector" "$tmp/spawnburst-symbols") || exit 1
printf '%s\n' "$object_symbols" | grep -q 'mehfn' ||
	fail "--profile-symbols stripped generated function symbols"

for workers in 1 2
do
	profile="$tmp/$workers.profile"
	MEHPROCS="$workers" MEH_PROFILE_OUTPUT="$profile" \
		MEH_PROFILE_INTERVAL_US=100 MEH_PROFILE_MAX_SAMPLES=1 \
		perl -e 'alarm 15; exec @ARGV' "$tmp/spawnburst" >"$tmp/$workers.out" ||
		fail "profiled workload timed out for MEHPROCS=$workers"
	grep -q '^MEHPROFILE 3$' "$profile" ||
		fail "missing profile header for MEHPROCS=$workers"
	awk '$1 == "samples" && $2 <= 1 { found=1 } END { exit !found }' "$profile" ||
		fail "profile was not bounded for MEHPROCS=$workers"
	samples=$(awk '$1 == "samples" { print $2 }' "$profile")
	if [ "$samples" -gt 0 ]
	then
		grep -q '^image [0-9][0-9]* 0x[0-9a-f][0-9a-f]* ' "$profile" ||
			fail "missing image table for MEHPROCS=$workers"
		grep -q '^sample [0-9][0-9]*:[0-9a-f][0-9a-f]*$' "$profile" ||
			fail "missing image-relative sample for MEHPROCS=$workers"
	fi

	trace="$tmp/$workers.trace"
	MEHPROCS="$workers" MEH_CORO_TRACE_OUTPUT="$trace" \
		MEH_CORO_TRACE_MAX_EVENTS=64 MEH_CORO_TRACE_SAMPLE_RATE=1 \
		perl -e 'alarm 15; exec @ARGV' "$tmp/spawnburst" \
		>"$tmp/$workers.trace.out" 2>"$tmp/$workers.trace.err" ||
		fail "traced workload timed out for MEHPROCS=$workers"
	grep -q '^MEHCOROTRACE 3$' "$trace" ||
		fail "missing trace header for MEHPROCS=$workers"
	awk '$1 == "sampled" && $2 >= 1 { found=1 } END { exit !found }' "$trace" ||
		fail "trace did not sample a lifecycle for MEHPROCS=$workers"
	grep -q '^event ' "$trace" ||
		fail "trace did not retain an event for MEHPROCS=$workers"
done

echo "coroutine profiler smoke: ok"
