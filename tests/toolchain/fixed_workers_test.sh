#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
seed=${MEH_STAGE1:-${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/build/standalone-v0/mehc}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-fixed-workers.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "fixed_workers_test: $*" >&2
	exit 1
}

[ -x "$seed" ] || fail "stage1 compiler not found: $seed"

for value in 0 257 invalid; do
	if  "$seed" emit-ir --stdlib "$root/stdlib" "$root/examples/basics/hello.meh" \
		--workers "$value" -o "$tmp/invalid.ll" --force \
		>"$tmp/invalid.out" 2>"$tmp/invalid.err"; then
		fail "accepted invalid --workers=$value"
	fi
	done
if  "$seed" emit-ir --stdlib "$root/stdlib" "$root/examples/basics/hello.meh" \
	--workers -o "$tmp/invalid.ll" --force >"$tmp/missing.out" 2>"$tmp/missing.err"; then
	fail "accepted missing --workers value"
fi
grep -q 'invalid --workers value' "$tmp/invalid.err" \
	|| fail "invalid worker diagnostic missing"

MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
	MEH_CACHE_DIR="$tmp/seed-cache" "$seed" build "$root/mehc" \
		--stdlib "$root/stdlib" -o "$tmp/stage2" --force >"$tmp/stage2-build.log" 2>&1 \
	|| { cat "$tmp/stage2-build.log" >&2; fail "could not build stage2"; }
compiler="$tmp/stage2"

llvm_opt=${LLVM_OPT:-}
if [ -z "$llvm_opt" ]; then
	for candidate in "$(command -v opt 2>/dev/null || true)" \
		/opt/homebrew/opt/llvm/bin/opt /usr/local/opt/llvm/bin/opt; do
		if [ -x "$candidate" ]; then llvm_opt="$candidate"; break; fi
	done
fi
[ -x "$llvm_opt" ] || fail "LLVM opt not found"

"$compiler" emit-ir --stdlib "$root/stdlib" "$root/examples/basics/hello.meh" \
	--workers 1 --profile-symbols -o "$tmp/fixed-one.ll" --force >/dev/null \
	|| fail "could not emit fixed-one IR"
"$llvm_opt" -S -O2 "$tmp/fixed-one.ll" -o "$tmp/fixed-one-opt.ll" \
	|| fail "could not optimise fixed-one IR"
for helper in coroStateLockEnter coroScopeGroupLockEnter; do
	if awk "/^define void @mehfn\\.${helper}\\(/,/^}/" "$tmp/fixed-one-opt.ll" \
		| grep -q 'meh_coro_lock_acquire'; then
		fail "fixed-one ${helper} retained a coroutine lock"
	fi
done
if awk '/^define void @mehfn\.coroSchedulerWake\(/,/^}/' "$tmp/fixed-one-opt.ll" \
	| grep -q 'meh_sched_ensure_workers'; then
	fail "fixed-one worker creation remained reachable"
fi
if awk '/^define void @mehfn\.meh_sched_ensure_workers\(/,/^}/' "$tmp/fixed-one-opt.ll" \
	| grep -q 'meh_native_thread_create'; then
	fail "fixed-one thread creation remained in ensure helper"
fi

build_fixture()
{
	workers=$1
	output=$2
	cache=$3
	source=$4
	MEH_CACHE_DIR="$cache" "$compiler" build --stdlib "$root/stdlib" \
		"$root/$source" --workers "$workers" \
		-o "$output" --force >"$tmp/build-$workers.log" 2>&1 \
		|| { cat "$tmp/build-$workers.log" >&2; fail "fixed-$workers fixture build failed"; }
}

build_fixture 10 "$tmp/fixed-ten" "$tmp/cache-ten" tests/toolchain/module_coro.meh
MEHPROCS=10 "$tmp/fixed-ten" >"$tmp/run-match.out" 2>"$tmp/run-match.err" \
	|| fail "matching MEHPROCS was rejected"
if ! env -u MEHPROCS "$tmp/fixed-ten" >"$tmp/run-absent.out" 2>"$tmp/run-absent.err"; then
	fail "absent MEHPROCS was rejected"
fi
if MEHPROCS=9 "$tmp/fixed-ten" >"$tmp/run-conflict.out" 2>"$tmp/run-conflict.err"; then
	fail "conflicting MEHPROCS was accepted"
fi
grep -q 'conflicts with fixed --workers=10' "$tmp/run-conflict.err" \
	|| fail "conflicting MEHPROCS diagnostic missing"
build_fixture 10 "$tmp/nonconcurrent" "$tmp/nonconcurrent-cache" tests/toolchain/print_ansi.meh
MEHPROCS=10 "$tmp/nonconcurrent" >"$tmp/run-nonconcurrent.out" 2>"$tmp/run-nonconcurrent.err" ||
	fail "fixed-ten non-concurrent run failed"
grep -q 'ansi' "$tmp/run-nonconcurrent.out" || fail "non-concurrent fixture did not run"
"$compiler" emit-ir --stdlib "$root/stdlib" "$root/tests/toolchain/print_ansi.meh" \
	--workers 10 --profile-symbols -o "$tmp/nonconcurrent.ll" --force >/dev/null \
	|| fail "could not emit non-concurrent IR"
if grep -q 'call.*@mehfn.coroRuntimeMain' "$tmp/nonconcurrent.ll"; then
	fail "non-concurrent fixed-ten fixture entered the coroutine scheduler"
fi

mkdir -p "$tmp/blocking-io"
cat >"$tmp/blocking-io/main.meh" <<'EOF'
extern fn blockingPipeOpen() int64
extern fn blockingPipeRead() int64
extern fn blockingPipeWrite() int64

fn unblockParent()
{
	if blockingPipeWrite() != 1 { exit(2) }
}

fn main()
{
	if blockingPipeOpen() != 0 { exit(3) }
	child = co unblockParent()
	if blockingPipeRead() != 73 { exit(4) }
	wait child
	println("blocking I/O scheduler progress: ok")
}
EOF
cat >"$tmp/blocking-io/pipe.c" <<'EOF'
#include <stdint.h>
#include <unistd.h>

static int descriptors[2];

int64_t blockingPipeOpen(void)
{
	return pipe(descriptors);
}

int64_t blockingPipeRead(void)
{
	unsigned char value = 0;
	const ssize_t result = read(descriptors[0], &value, 1);
	close(descriptors[0]);
	return result == 1 ? value : -1;
}

int64_t blockingPipeWrite(void)
{
	const unsigned char value = 73;
	const ssize_t result = write(descriptors[1], &value, 1);
	close(descriptors[1]);
	return result;
}
EOF
MEH_CACHE_DIR="$tmp/blocking-cache" "$compiler" build --stdlib "$root/stdlib" \
	"$tmp/blocking-io/main.meh" -o "$tmp/blocking-io-test" \
	--force >"$tmp/blocking-build.log" 2>&1 || {
	cat "$tmp/blocking-build.log" >&2
	fail "blocking-I/O fixture build failed"
}
MEHPROCS=2 perl -e 'alarm 10; exec @ARGV' "$tmp/blocking-io-test" \
	>"$tmp/blocking-run.log" 2>&1 || {
	cat "$tmp/blocking-run.log" >&2
	fail "child did not unblock its parent's pipe read"
}
grep -q '^blocking I/O scheduler progress: ok$' "$tmp/blocking-run.log" ||
	fail "blocking-I/O fixture produced unexpected output"

build_fixture 1 "$tmp/cache-one" "$tmp/cache" tests/toolchain/module_coro.meh
cp "$tmp/cache-one" "$tmp/cache-one-worker1"
MEH_CACHE_DIR="$tmp/cache" "$compiler" build --stdlib "$root/stdlib" \
	"$root/tests/toolchain/module_coro.meh" --workers 1 \
	-o "$tmp/cache-one" >"$tmp/cache-hit.log" 2>&1 \
	|| { cat "$tmp/cache-hit.log" >&2; fail "matching worker cache rebuild failed"; }
grep -q 'up to date (cached)' "$tmp/cache-hit.log" \
	|| fail "matching worker cache entry was not reused"
MEH_CACHE_DIR="$tmp/cache" "$compiler" build --stdlib "$root/stdlib" \
	"$root/tests/toolchain/module_coro.meh" --workers 2 \
	-o "$tmp/cache-one" >"$tmp/cache-miss.log" 2>&1 \
	|| { cat "$tmp/cache-miss.log" >&2; fail "different worker cache rebuild failed"; }
if grep -q 'up to date (cached)' "$tmp/cache-miss.log"; then
	fail "different worker count incorrectly reused cache"
fi
build_fixture 2 "$tmp/cache-two" "$tmp/cache-two-dir" tests/toolchain/module_coro.meh
if cmp -s "$tmp/cache-one-worker1" "$tmp/cache-two"; then
	fail "fixed worker count did not affect output artefact"
fi

echo "fixed workers: ok"
