#!/bin/sh
set -eu

root="$(cd "$(dirname "$0")/../.." && pwd)"
. "$root/scripts/bench-lib.sh"
bench_require_root "$root"
compiler="${1:-mehc}"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

case "$compiler" in
*/build/standalone-v0/mehc)
	MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
		MEH_CACHE_DIR="$tmp/cache" "$compiler" build \
		"$root/tests/concurrency/coro_arena_stress.meh" -o "$tmp/stress" \
		--runtime full --stdlib "$root/stdlib" --force >/dev/null
;;
*)
	env -u MEH_RUNTIME -u MEH_RUNTIME_LIB  \
		MEH_CACHE_DIR="$tmp/cache" "$compiler" build \
		"$root/tests/concurrency/coro_arena_stress.meh" -o "$tmp/stress" \
		--runtime full --stdlib "$root/stdlib" --force >/dev/null
;;
esac

run_clear()
{
	name="$1"
	shift
	env MEHPROCS=2 MEH_ARENA_STRESS_BURSTS=0 MEH_CORO_STATS=1 MEH_CORO_SECRECY=clear "$@" \
		"$tmp/stress" >"$tmp/$name.out" 2>&1
	grep -q '^coroutine arena stress ok$' "$tmp/$name.out"
	grep -Eq 'scrub_regions=[1-9][0-9]*' "$tmp/$name.out"
}

run_clear arena
run_clear private env MEH_ARENA=0
run_clear undersized env MEH_ARENA_SIZE=1280

env MEHPROCS=2 MEH_ARENA_STRESS_BURSTS=0 MEH_CORO_STATS=1 MEH_CORO_SECRECY=unknown "$tmp/stress" \
	>"$tmp/ordinary.out" 2>&1
grep -q '^coroutine arena stress ok$' "$tmp/ordinary.out"
grep -Eq 'scrub_regions=0 scrub_bytes=0' "$tmp/ordinary.out"

# Recursive spawning repeatedly shares recycled descriptors across workers.
# Scrubbing after publication can erase a descriptor's newly assigned task.
env -u MEH_RUNTIME_LIB  \
	MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" MEH_CACHE_DIR="$tmp/cache" \
	"$compiler" build "$MEH_BENCH_ROOT/coro/meh/fanout.meh" --runtime full --stdlib "$root/stdlib" \
	-o "$tmp/fanout" --force >"$tmp/fanout.build" 2>&1 || {
	cat "$tmp/fanout.build" >&2
	exit 1
}
for repeat in 1 2 3
do
	env MEHPROCS=10 MEH_CORO_SECRECY=clear \
		perl -e 'alarm 20; exec @ARGV' "$tmp/fanout" >"$tmp/fanout.out" 2>&1 || {
		cat "$tmp/fanout.out" >&2
		echo "coroutine secrecy: shared descriptor reuse failed" >&2
		exit 1
	}
	grep -q '^fanout 100000 -> 100000$' "$tmp/fanout.out"
done

echo "coroutine secrecy: ok"
