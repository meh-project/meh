#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
. "$root/scripts/bench-lib.sh"
bench_require_root "$root"
case "$(uname -s):$(uname -m)" in
	Darwin:arm64) ;;
	*) echo 'darwin_arm64_synchronisation_test: omitted (requires Darwin/arm64)'; exit 0 ;;
esac

compiler=${1:-}
stdlib=${2:-}
timeout=$(command -v gtimeout || command -v timeout || true)
fail()
{
	echo "darwin_arm64_synchronisation_test: $*" >&2
	exit 1
}
[ -n "$compiler" ] && [ -n "$stdlib" ] || fail "usage: $0 COMPILER STDLIB"
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
[ -x "$compiler" ] || fail "compiler is not executable: $compiler"
[ -d "$stdlib" ] || fail "stdlib directory not found: $stdlib"
[ -n "$timeout" ] || fail 'gtimeout or timeout is required'

tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-darwin-arm64-sync.XXXXXX")
cleanup() { rm -rf "$tmp"; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

run()
{
	backend=$1
	workers=$2
	limit=$3
	shift 3
	env -u MEH_RUNTIME -u MEH_RUNTIME_LIB MEH_BACKEND="${backend#darwin-arm64}" \
		MEH_CACHE_DIR="$tmp/cache-$backend" MEHPROCS="$workers" \
		"$timeout" -k 5 "$limit" "$@"
}

build()
{
	backend=$1
	fixture=$2
	name=${fixture##*/}
	output="$tmp/$backend-$name"
	log="$tmp/$backend-$name-build.log"
	case "$fixture" in /*) source=$fixture ;; *) source="$root/$fixture" ;; esac
	if run "$backend" 1 90 "$compiler" build "$source" \
		--stdlib "$stdlib" --static-runtime --static-stdlib --force \
		--output "$output" >"$log" 2>&1
	then :
	else
		status=$?
		cat "$log" >&2
		fail "$backend build failed or timed out (status $status): $fixture"
	fi
	[ -x "$output" ] || fail "$backend build produced no executable: $fixture"
}

stateFixture="$tmp/state_transitions.meh"
cat "$root/tests/concurrency/state_transitions.meh" >"$stateFixture"
cat >>"$stateFixture" <<'EOF'

fn main()
{
	failures = 0
	t = new test.Tester
	testCloseWakesReceiver(t)
	failures = failures + t.summary("testCloseWakesReceiver")
	t = new test.Tester
	testCancelParkedReceiver(t)
	failures = failures + t.summary("testCancelParkedReceiver")
	t = new test.Tester
	testWaitgroupReuse(t)
	failures = failures + t.summary("testWaitgroupReuse")
	t = new test.Tester
	testSynchronisationResults(t)
	failures = failures + t.summary("testSynchronisationResults")
	exit(failures)
}
EOF

check_success()
{
	backend=$1
	fixture=$2
	workers=$3
	stdoutExpected=$4
	stderrExpected=$5
	name=${fixture##*/}
	stdout="$tmp/$backend-$name-$workers.stdout"
	stderr="$tmp/$backend-$name-$workers.stderr"
	if run "$backend" "$workers" 10 "$tmp/$backend-$name" >"$stdout" 2>"$stderr"
	then :
	else
		status=$?
		cat "$stdout" "$stderr" >&2
		fail "$backend fixture failed or timed out (status $status): $fixture, MEHPROCS=$workers"
	fi
	printf '%s' "$stdoutExpected" >"$tmp/expected.stdout"
	printf '%s' "$stderrExpected" >"$tmp/expected.stderr"
	cmp -s "$tmp/expected.stdout" "$stdout" || { cat "$stdout" >&2; fail "$backend stdout mismatch: $fixture, MEHPROCS=$workers"; }
	cmp -s "$tmp/expected.stderr" "$stderr" || { cat "$stderr" >&2; fail "$backend stderr mismatch: $fixture, MEHPROCS=$workers"; }
	echo "ok $backend $fixture MEHPROCS=$workers status=0"
}

check_failure()
{
	backend=$1
	fixture=$2
	pattern=$3
	name=${fixture##*/}
	stdout="$tmp/$backend-$name.stdout"
	stderr="$tmp/$backend-$name.stderr"
	if run "$backend" 1 10 "$tmp/$backend-$name" >"$stdout" 2>"$stderr"
	then fail "$backend fixture unexpectedly succeeded: $fixture"
	else status=$?; fi
	[ "$status" -ne 124 ] && [ "$status" -ne 137 ] || fail "$fixture timed out under $backend"
	[ ! -s "$stdout" ] || { cat "$stdout" >&2; fail "$fixture wrote unexpected stdout"; }
	grep -Fq "$pattern" "$stderr" || { cat "$stderr" >&2; fail "$backend $fixture missing diagnostic: $pattern"; }
	echo "ok $backend $fixture status=$status diagnostic='$pattern'"
}

for backend in llvm darwin-arm64
do
	build "$backend" "$MEH_BENCH_ROOT/darwin-arm64/synchronisation.meh"
	build "$backend" tests/concurrency/cancel_waiters.meh
done

syncOut='synchronisation handles ok: 10000
'
syncErr='synchronisation handles stderr ok
'
cancelOut='mutex cancellation ok
waitgroup cancellation ok
'
for workers in 1 4
do
	for backend in llvm darwin-arm64
	do
		check_success "$backend" "$MEH_BENCH_ROOT/darwin-arm64/synchronisation.meh" "$workers" "$syncOut" "$syncErr"
		check_success "$backend" tests/concurrency/cancel_waiters.meh "$workers" "$cancelOut" ''
	done
done

for fixture in waitgroup_negative_add waitgroup_negative_done mutex_deadlock waitgroup_deadlock
do
	case "$fixture" in
		waitgroup_negative_add) pattern='waitgroup Add of a negative delta' ;;
		waitgroup_negative_done) pattern='waitgroup Done when the counter is already zero' ;;
		mutex_deadlock) pattern='waiting to lock a mutex' ;;
		waitgroup_deadlock) pattern='waiting on a waitgroup' ;;
	esac
	path="tests/concurrency/$fixture.meh"
	for backend in llvm darwin-arm64
	do build "$backend" "$path"; done
	check_failure llvm "$path" "$pattern"
	llvmStatus=$status
	check_failure darwin-arm64 "$path" "$pattern"
	[ "$llvmStatus" = "$status" ] || fail "$fixture status differs: LLVM=$llvmStatus darwin-arm64=$status"
done

# Build the test harness once with one compiler worker. The executable itself
# is then exercised with both scheduler worker counts.
for backend in llvm darwin-arm64
do
	build "$backend" "$stateFixture"
	for workers in 1 4
	do
		log="$tmp/$backend-state-transitions-$workers.log"
		if run "$backend" "$workers" 10 "$tmp/$backend-state_transitions.meh" >"$log" 2>&1
		then :
		else
			status=$?
			cat "$log" >&2
			fail "$backend broader state-transition executable failed or timed out (status $status, MEHPROCS=$workers)"
		fi
		for test in testCloseWakesReceiver testCancelParkedReceiver testWaitgroupReuse testSynchronisationResults
		do
			grep -q "ok $test" "$log" || { cat "$log" >&2; fail "$backend broader gate omitted $test at MEHPROCS=$workers"; }
		done
		echo "ok $backend state_transitions MEHPROCS=$workers all four concurrency checks"
	done
done

echo 'Darwin/arm64 synchronisation differential: ok'
