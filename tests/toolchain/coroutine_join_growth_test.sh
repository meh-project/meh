#!/bin/bash
set -eo pipefail
compiler=${1:?compiler executable required}
stdlib=${2:?standard library directory required}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
limit=$(command -v gtimeout || command -v timeout)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-join-growth.XXXXXX")
cleanup() {
	status=$?
	if [[ $status == 0 && ${MEH_KEEP_TEST_ARTIFACTS:-0} != 1 ]]; then rm -rf "$tmp"
	else printf 'Join growth artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
cp -R "$stdlib" "$tmp/stdlib"
cat > "$tmp/stdlib/runtime/join_growth_probe.meh" <<'MEH'
@mod runtime
fn RuntimeJoinGrowthParked(id:int64) bool
{
	coroStateLockEnter()
	coro = coroLookup(id)
	parked = coro != uint(0) and coroStateGet(coro) == CoroStateParked and
		rawLoad64(coro, CoroDescriptorParkKindOffset) == 4
	coroStateLockExit()
	ret parked
}
fn RuntimeJoinGrowthCapacity() int64
{
	coroStateLockEnter()
	capacity = regCap
	coroStateLockExit()
	ret capacity
}
fn RuntimeJoinGrowthYield() { _ = coroPollingYield() }
MEH
printf 'parked join growth ok\n' > "$tmp/expected.stdout"
printf 'nested five arguments ok\n' > "$tmp/nested.stdout"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"
backends=llvm
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) backends='native llvm' ;; esac
unset MEH_RUNTIME MEH_RUNTIME_LIB MEH_BACKEND_OBJECT_ONLY
for backend in $backends; do
	selected=; [[ $backend != llvm ]] || selected=llvm
	for instrumentation in ${MEH_JOIN_INSTRUMENTATION:-none address thread}; do
		options=(); [[ $instrumentation == none ]] || options+=(--sanitize="$instrumentation")
		for fixture in coroutine_join_growth arm64_coroutine_nested_arguments; do
			if ! MEH_BACKEND="$selected" MEH_CACHE_DIR="$tmp/cache-$backend-$instrumentation" \
				"$limit" -k 5 600 "$compiler" build "$root/tests/toolchain/fixtures/$fixture.meh" \
				--stdlib "$tmp/stdlib" --runtime full --static-runtime --static-stdlib --opt=balanced \
				"${options[@]+"${options[@]}"}" --force -o "$tmp/program" > "$tmp/build.log" 2>&1; then
				cat "$tmp/build.log" >&2; exit 1
			fi
			for workers in 1 2 4 10; do
				for arena in 1536 65536; do
					stem="$tmp/$backend-$instrumentation-$fixture-$workers-$arena"
					if ! MEHPROCS="$workers" MEH_ARENA=1 MEH_ARENA_SIZE="$arena" MEH_CORO_SECRECY=clear MEH_LEAK=1 \
						ASAN_OPTIONS=halt_on_error=1 TSAN_OPTIONS=halt_on_error=1 \
						"$limit" -k 2 30 "$tmp/program" > "$stem.stdout" 2> "$stem.stderr"; then
						cat "$stem.stdout" "$stem.stderr" >&2; exit 1
					fi
					expected="$tmp/expected.stdout"
					[[ $fixture != arm64_coroutine_nested_arguments ]] || expected="$tmp/nested.stdout"
					cmp "$expected" "$stem.stdout"
					cmp "$tmp/expected.stderr" "$stem.stderr"
				done
			done
		done
		printf 'PASS parked joins %s %s\n' "$backend" "$instrumentation"
	done
done
