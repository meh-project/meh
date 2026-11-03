#!/bin/sh
set -eu

compiler=${1:?usage: llvm_private_runtime_tsan_test.sh COMPILER STDLIB}
stdlib=${2:?usage: llvm_private_runtime_tsan_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
case "$(uname -s):$(uname -m)" in Darwin:arm64) ;; *) exit 0 ;; esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
fixture="$root/tests/toolchain/fixtures/tsan_runtime_exclusion"
timeout=$(command -v gtimeout || command -v timeout || true)
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] || exit 1
out=$(mktemp -d "${TMPDIR:-/tmp}/meh-private-runtime-tsan.XXXXXX")
cleanup()
{
	rc=$?
	trap - EXIT
	if [ "$rc" -eq 0 ]; then rm -rf "$out"; else echo "llvm_private_runtime_tsan_test: artifacts preserved in $out" >&2; fi
	exit "$rc"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

fail()
{
	echo "llvm_private_runtime_tsan_test: $*" >&2
	exit 1
}

build()
{
	name=$1 source=$2
	if MEH_BACKEND=llvm MEH_CACHE_DIR="$out/cache-$name" \
		MEHPROCS=1 "$timeout" -k 10 120 \
		"$compiler" build "$source" --stdlib "$stdlib" --runtime full \
		--static-runtime --static-stdlib --sanitize=thread --debug-info \
		--force -o "$out/$name" >"$out/$name.build.log" 2>&1; then
		echo 0 >"$out/$name.build.status"
	else
		rc=$?
		echo "$rc" >"$out/$name.build.status"
		cat "$out/$name.build.log" >&2
		fail "$name build failed with status $rc"
	fi
}

run_safe()
{
	name=$1
	if MEHPROCS=1 MEH_LEAK=1 TSAN_OPTIONS=halt_on_error=1:abort_on_error=0:exitcode=66 \
		"$timeout" -k 5 10 "$out/$name" >"$out/$name.stdout" \
		2>"$out/$name.stderr"; then :; else
		rc=$?
		echo "$rc" >"$out/$name.status"
		cat "$out/$name.stdout" "$out/$name.stderr" >&2
		fail "$name exited $rc"
	fi
	echo 0 >"$out/$name.status"
	if grep -qi 'ThreadSanitizer.*data race' "$out/$name.stderr"; then
		cat "$out/$name.stderr" >&2
		fail "$name reported a protected access"
	fi
	[ ! -s "$out/$name.stdout" ] || fail "$name wrote unexpected output"
	printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' >"$out/expected.leaks"
	cmp "$out/expected.leaks" "$out/$name.stderr" || {
		cat "$out/$name.stderr" >&2
		fail "$name leak report differs"
	}
}

run_race()
{
	name=$1 witness=$2
	if MEHPROCS=1 TSAN_OPTIONS=halt_on_error=1:abort_on_error=0:exitcode=66 \
		"$timeout" -k 5 10 "$out/$name" >"$out/$name.stdout" \
		2>"$out/$name.stderr"; then
		echo 0 >"$out/$name.status"
		cat "$out/$name.stdout" "$out/$name.stderr" >&2
		fail "$name missed a race"
	else
		rc=$?
		echo "$rc" >"$out/$name.status"
	fi
	[ "$rc" -eq 66 ] || {
		cat "$out/$name.stdout" "$out/$name.stderr" >&2
		fail "$name exited $rc instead of 66"
	}
	grep -qi 'ThreadSanitizer.*data race' "$out/$name.stderr" || fail "$name lacks a race report"
	grep -Fq "mehfn.$witness" "$out/$name.stderr" || {
		cat "$out/$name.stderr" >&2
		fail "$name lacks user frame $witness"
	}
	grep -Eqi 'Write of size 8 at 0x[0-9a-f]+' "$out/$name.stderr" || fail "$name lacks write address"
	grep -Eqi 'Previous read of size 8 at 0x[0-9a-f]+' "$out/$name.stderr" || fail "$name lacks read address"
	write_addr=$(sed -nE 's/.*Write of size 8 at (0x[0-9a-f]+).*/\1/ip' "$out/$name.stderr" | head -1)
	read_addr=$(sed -nE 's/.*Previous read of size 8 at (0x[0-9a-f]+).*/\1/ip' "$out/$name.stderr" | head -1)
	[ -n "$write_addr" ] && [ "$write_addr" = "$read_addr" ] || fail "$name accesses differ"
}

check_instrumentation()
{
	binary=$1
	otool -tvV "$binary" >"$out/instrumentation.asm" || fail "otool failed"

	private_body()
	{
		symbol=$1
		awk -v sym="_$symbol:" '$0 == sym { on=1; next } on && /^_[[:alnum:]_.]+:$/ { exit } on { print }' \
			"$out/instrumentation.asm"
	}
	for symbol in mehfn.runtimeRawAlloc mehfn.coroLockAcquire; do
		body=$(private_body "$symbol")
		[ -n "$body" ] || fail "missing $symbol disassembly"
		if printf '%s\n' "$body" | grep -q '___tsan_atomic'; then
			fail "$symbol still calls a TSan atomic callback"
		fi
	done
	public_body=$(private_body mehfn.raceAtomicAdd64)
	[ -n "$public_body" ] || fail "missing raceAtomicAdd64 disassembly"
	printf '%s\n' "$public_body" | grep -q '___tsan_atomic64_fetch_add' || \
		fail "raceAtomicAdd64 lost its public TSan atomic callback"
}

for family in indexed_list foreach_list; do
	build "$family-safe" "$fixture/$family-safe.meh"
	run_safe "$family-safe"
	build "$family-race" "$fixture/$family-race.meh"
	run_race "$family-race" "$([ "$family" = indexed_list ] && echo access || echo update)"
done
build yield-llvm "$root/tests/toolchain/fixtures/tsan_stack_reuse/yield_race/main.meh"
run_race yield-llvm writeShared
check_instrumentation "$out/yield-llvm"
echo 'llvm_private_runtime_tsan_test: safe index/foreach passed; both races reported; private/public atomics verified'
