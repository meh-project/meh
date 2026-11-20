#!/usr/bin/env bash
# Hold the creator before publishing its first successful pthread_create count.
# Exercise real lock helpers from that worker, without timing-based ordering.
set -euo pipefail
case "$(uname -s):$(uname -m)" in
	Darwin:arm64|Darwin:aarch64) ;;
	*) echo 'worker startup lock test: requires Darwin/arm64'; exit 0 ;;
esac
compiler=${1:?compiler path required}
stdlib=${2:?standard library path required}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=$(CDPATH= cd -- "$(dirname -- "$compiler")" && pwd)/$(basename "$compiler")
stdlib=$(CDPATH= cd -- "$stdlib" && pwd)
timeout_bin=$(command -v gtimeout || command -v timeout)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-worker-start.XXXXXX")
cleanup() {
	status=$?
	if ((status == 0)); then rm -rf "$tmp"; else printf 'worker startup artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir -p "$tmp/input/coro_worker_start"
cp -R "$stdlib" "$tmp/stdlib"
cp "$root/tests/toolchain/fixtures/coro_worker_start/main.meh" "$tmp/input/main.meh"
cp "$root/tests/toolchain/fixtures/coro_worker_start/native.c" "$tmp/input/coro_worker_start/native.c"
# Replace only the unsupported benchmark identity hook in the private copy.
# The production lock helpers and worker creation remain intact.
runtime_source="$tmp/stdlib/runtime/coro.meh"
benchmark_source="$tmp/stdlib/runtime/coro_benchmark.meh"
if [[ ! -f $benchmark_source ]]; then benchmark_source="$runtime_source"; fi
perl -0777 - "$benchmark_source" "$root/tests/toolchain/fixtures/coro_worker_start/probe.meh" <<'PERL'
use strict; use warnings;
my ($path, $probe_path) = @ARGV;
open my $in, '<', $path or die $!; local $/; my $source = <$in>; close $in;
open my $probe, '<', $probe_path or die $!; my $body = <$probe>; close $probe;
$source =~ s/^fn RuntimeBenchmarkWorkerIdentity\(\) int64\n\{.*?^\}/$body/ms == 1 or die "identity hook changed\n";
open my $out, '>', $path or die $!; print {$out} $source; close $out or die $!;
PERL
perl -0777 -i -pe '
	s/^(\t\tcoroWorkerThreadCount = coroWorkerThreadCount \+ 1\n)/\t\tmeh_startup_probe_creator_wait(i)\n$1/m == 1 or die "worker count publication changed\n";
' "$runtime_source"
cat > "$tmp/stdlib/runtime/coro_startup_probe.meh" <<'MEH'
@mod runtime
extern fn meh_startup_probe_creator_wait(index:int64)
extern fn meh_startup_probe_done()
MEH
unset MEH_RUNTIME MEH_RUNTIME_LIB MEH_BACKEND MEH_BACKEND_OBJECT_ONLY MEH_LEAK MEH_CORO_STATS MEH_MEMORY_STATS
unset MEH_PROFILE_OUTPUT MEH_CORO_TRACE_OUTPUT MEH_ARENA MEH_ARENA_SIZE MEH_STACK_SIZE MEH_STACK_LIMIT
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"
build() {
	backend=$1
	name=$2
	shift 2
	selected=''; if [[ $backend == llvm ]]; then selected=llvm; fi
	if ! MEH_BACKEND=$selected MEH_ARM64_PIPELINE=neon MEH_CACHE_DIR="$tmp/cache" "$timeout_bin" -k 5 240 \
		"$compiler" build "$tmp/input/main.meh" --stdlib "$tmp/stdlib" --runtime full \
		--static-runtime --static-stdlib -Obalanced --force "$@" -o "$tmp/$name" > "$tmp/$name.build.log" 2>&1; then
		cat "$tmp/$name.build.log" >&2; exit 1
	fi
}
run() {
	name=$1; workers=$2; mask=$3
	if ! MEHPROCS=$workers MEH_LEAK=1 "$timeout_bin" -k 5 30 "$tmp/$name" > "$tmp/run.stdout" 2> "$tmp/run.stderr"; then
		cat "$tmp/run.stdout" "$tmp/run.stderr" >&2; exit 1
	fi
	printf 'startup lock mask %s\n' "$mask" > "$tmp/expected.stdout"
	cmp "$tmp/expected.stdout" "$tmp/run.stdout"
	cmp "$tmp/expected.stderr" "$tmp/run.stderr"
}
for backend in native llvm; do
	build "$backend" "$backend"
	for workers in 1 2 4 10; do
		mask=127; if ((workers == 1)); then mask=0; fi
		run "$backend" "$workers" "$mask"
	done
	build "$backend" "$backend-fixed-one" --workers=1
	run "$backend-fixed-one" 1 0
	echo "worker startup locks: $backend dynamic and fixed-one passed"
done
guard_sources=("$runtime_source")
for name in coro_wait coro_discovery; do
	if [[ -f $tmp/stdlib/runtime/$name.meh ]]; then
		guard_sources+=("$tmp/stdlib/runtime/$name.meh")
	fi
done
channel_sources=("$tmp/stdlib/runtime/chan.meh")
if [[ -f $tmp/stdlib/runtime/chan_select_order.meh ]]; then
	channel_sources+=("$tmp/stdlib/runtime/chan_select_order.meh")
fi
for source in "${channel_sources[@]}"; do
	cp "$source" "$tmp/positive-${source##*/}"
done
scope_source="$tmp/stdlib/runtime/coro_scope.meh"
if [[ ! -f $scope_source ]]; then scope_source="$tmp/stdlib/runtime/coro.meh"; fi
# Restore the former guards only in the disposable library. The same probe
# must now observe the startup bug, proving it distinguishes the old policy.
perl -0777 -i -pe '
	$total += s/if !coroCountsUseAtomic\(\)/if coroFixedWorkerTotal == 1 or coroWorkerThreadCount == 0/g;
	END { $total == 8 or die "scalar guard anchors changed\n"; }
' "${guard_sources[@]}"
perl -0777 -i -pe '
	$n = s/(fn coroScopeGroupLock(?:Enter|Exit)\([^}]+)if coroCountsUseAtomic\(\)/${1}if coroFixedWorkerTotal != 1 and coroWorkerThreadCount != 0/g;
	$n == 2 or die "scope guard anchors changed\n";
' "$scope_source"
perl -0777 -i -pe '
	$total += s/if !coroCountsUseAtomic\(\) \{ ret \}/if coroWorkerThreadCount == 0 { ret }/g;
	END { $total == 6 or die "channel guard anchors changed\n"; }
' "${channel_sources[@]}"
build native negative-control
run negative-control 2 0
echo 'worker startup locks: former guards reproduce mask 0'
# Creation failures use a separate private source without the creator barrier.
for source in "${guard_sources[@]}" "$benchmark_source"; do
	cp "$stdlib/runtime/${source##*/}" "$source"
done
if [[ ${scope_source##*/} == coro_scope.meh ]]; then
	cp "$stdlib/runtime/coro_scope.meh" "$scope_source"
fi
for source in "${channel_sources[@]}"; do
	cp "$tmp/positive-${source##*/}" "$source"
done
cp "$root/tests/toolchain/fixtures/coro_worker_start/failure-main.meh" "$tmp/input/main.meh"
cp "$root/tests/toolchain/fixtures/coro_worker_start/failure-runtime.meh" "$tmp/stdlib/runtime/coro_startup_probe.meh"
perl -0777 - "$benchmark_source" "$root/tests/toolchain/fixtures/coro_worker_start/failure-pool.meh" <<'PERL'
use strict; use warnings;
my ($path, $probe_path) = @ARGV;
open my $in, '<', $path or die $!; local $/; my $source = <$in>; close $in;
open my $probe, '<', $probe_path or die $!; my $body = <$probe>; close $probe;
$source =~ s/^fn RuntimeBenchmarkPoolStart\(\) int64\n\{.*?^\}/$body/ms == 1 or die "pool hook changed\n";
open my $out, '>', $path or die $!; print {$out} $source; close $out or die $!;
PERL
perl -0777 -i -pe '
	s/if meh_native_thread_create\(thread, 0, entry, uint\(i \+ 1\)\)/if probeThreadCreate(thread, 0, entry, uint(i + 1))/ == 1 or die "creation call changed\n";
' "$runtime_source"
for backend in native llvm; do
	build "$backend" "$backend-failure"
	for workers in 2 4 10; do
		failures=(1); if ((workers > 2)); then failures+=(2); fi
		for failure in "${failures[@]}"; do
			if ! MEHPROCS=$workers MEH_PROBE_FAILURE_AT=$failure MEH_LEAK=1 "$timeout_bin" -k 5 30 \
				"$tmp/$backend-failure" > "$tmp/run.stdout" 2> "$tmp/run.stderr"; then
				cat "$tmp/run.stdout" "$tmp/run.stderr" >&2; exit 1
			fi
			printf 'worker creation failure recovery ok\n' > "$tmp/expected.stdout"
			cmp "$tmp/expected.stdout" "$tmp/run.stdout"
			cmp "$tmp/expected.stderr" "$tmp/run.stderr"
		done
	done
	echo "worker startup locks: $backend full/partial creation failures passed"
done
