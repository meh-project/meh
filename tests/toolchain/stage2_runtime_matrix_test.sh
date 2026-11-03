#!/bin/sh
set -eu

root="$(cd "$(dirname "$0")/../.." && pwd)"
seed="${1:-${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/build/standalone-v0/mehc}"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/meh-stage2-matrix.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "stage2_runtime_matrix: $*" >&2
	exit 1
}

[ -x "$seed" ] || fail "stage1 compiler not found: $seed"

if ! MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
	MEH_CACHE_DIR="$tmp/seed-cache" "$seed" build "$root/mehc" \
	--stdlib "$root/stdlib" -o "$tmp/stage2" --force >"$tmp/stage2-build.log" 2>&1
then
	cat "$tmp/stage2-build.log" >&2
	fail "could not build stage2"
fi

[ -x "$tmp/stage2" ] || fail "stage2 compiler was not produced"

if ! MEH_CACHE_DIR="$tmp/regex-cache" "$tmp/stage2" \
	build --stdlib "$root/stdlib" "$root/tests/toolchain/regex_ownership.meh" -o "$tmp/regex-ownership" \
	--force >"$tmp/regex-build.log" 2>&1
then
	cat "$tmp/regex-build.log" >&2
	fail "could not build regex ownership fixture"
fi

if ! "$tmp/regex-ownership" >"$tmp/regex-run.log" 2>&1
then
	cat "$tmp/regex-run.log" >&2
	fail "regex ownership fixture failed"
fi

grep -q '^regex ownership ok$' "$tmp/regex-run.log" || fail "regex ownership fixture output was unexpected"

export MEH="$tmp/stage2"
export MEHPROCS=2

"$root/tests/concurrency/state_transitions_test.sh"
"$root/tests/concurrency/deadlock_diagnostics_test.sh"
"$root/tests/concurrency/coro_arena_stress_test.sh" "$tmp/stage2"
"$root/tests/concurrency/stack_migration_test.sh" "$tmp/stage2"
"$root/tests/toolchain/morestack_migration_test.sh"
"$root/tests/concurrency/coro_secrecy_test.sh" "$tmp/stage2"
"$root/tests/concurrency/select_unbuffered_direct_test.sh" "$tmp/stage2"
"$root/tests/toolchain/native_parallel_test.sh"
"$root/tests/toolchain/coro_context_abi_test.sh"
"$root/tests/toolchain/coro_zero_test.sh"
"$root/tests/toolchain/coro_stack_entry_test.sh" "$tmp/stage2"
if [ "${MEH_STAGE2_TLS_ACCEPTANCE:-0}" = 1 ]; then
	"$root/scripts/extended-tests.sh" toolchain/tls_root_recovery_test.sh "$tmp/stage2"
fi

if ! MEH_CACHE_DIR="$tmp/select-cache" "$tmp/stage2" \
	build --stdlib "$root/stdlib" "$root/tests/concurrency/select_stress.meh" -o "$tmp/select" \
	--force >"$tmp/select-build.log" 2>&1
then
	cat "$tmp/select-build.log" >&2
	fail "could not build select stress fixture"
fi

for buffer in 0 256
do
	if ! MEHPROCS=2 SS_C=4 SS_K=10000 SS_BUF="$buffer" "$tmp/select" \
		>"$tmp/select-run-$buffer.log" 2>&1
	then
		cat "$tmp/select-run-$buffer.log" >&2
		fail "select stress fixture failed with SS_BUF=$buffer"
	fi

	grep -q 'min=10000 max=10000' "$tmp/select-run-$buffer.log" || {
		cat "$tmp/select-run-$buffer.log" >&2
		fail "select stress reported unfair delivery with SS_BUF=$buffer"
	}
done

echo "stage2 runtime matrix: ok"
