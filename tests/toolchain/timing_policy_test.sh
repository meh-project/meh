#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: timing_policy_test.sh COMPILER FROZEN_STDLIB [CACHE_DIR]}
stdlib=${2:?usage: timing_policy_test.sh COMPILER FROZEN_STDLIB [CACHE_DIR]}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
timeout=$(command -v gtimeout || command -v timeout)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-timing-policy.XXXXXX")
cache=${3:-"$tmp/cache"}
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Timing policy artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/unit"
cp "$root/tests/toolchain/fixtures/timing_policy.meh" "$tmp/unit/main.meh"
ruby - "$stdlib" "$tmp/unit" <<'RUBY'
stdlib, output = ARGV
def extract(source, name, indent='')
 lines = source.lines; first = lines.index { |line| line.match?(/^#{indent}fn #{Regexp.escape(name)}\(/) }; abort name unless first
 depth = 0; opened = false; result = []
 lines[first..].each do |line|
  result << line; depth += line.count('{') - line.count('}'); opened ||= line.include?('{')
  break if opened && depth == 0
 end
 result.join
end
source = %w[coro coro_registry coro_cancel coro_benchmark].map do |name|
 path = "#{stdlib}/runtime/#{name}.meh"
 File.read(path) if File.file?(path)
end.compact.join("\n")
names = %w[joinTimeout cancelTimeout RuntimeBenchmarkPoolStart RuntimeBenchmarkPoolWake runtimeMonotonic coroStateLockEnter coroStateLockExit rawLoad64 rawLoadPtr raceAcquire coroPollingYield sleep cancel coroBenchmarkInit coroConfiguredWorkerTotal meh_sched_ensure_workers rawAtomicAdd64 meh_sched_lock meh_sched_unlock rawStore64 meh_sched_broadcast eprintln regCap joinCompleted regSlots coroRaceEnabled coroBenchmarkReady coroBenchmarkIdle coroBenchmarkWakeGeneration coroBenchmarkWakeAcknowledged coroWorkerThreadCount]
renames = names.to_h { |name| [name,'timing' + name[0].upcase + name[1..]] }
body = names.first(4).map { |name| extract(source,name) }.join("\n")
body = body.gsub(/\b(?:#{renames.keys.join('|')})\b/) { |name| renames.fetch(name) }
body = body.gsub('timingEprintln("benchmark pool wake', 'timingWakeEprintln("benchmark pool wake')
File.write("#{output}/runtime.meh",body)
source = File.read("#{stdlib}/benchmark/benchmark.meh")
methods = %w[init step stop bestOf].map { |name| extract(source,name,"\t") }.join("\n")
methods += "\n}\n" + extract(source,'benchmarkTargetReached')
methods = methods.gsub(/\bnano\b/,'timingWall').gsub(/\bruntimeMonotonic\b/,'timingRuntimeMonotonic').gsub(/\bbenchmarkTargetReached\b/,'timingBenchmarkTargetReached')
File.write("#{output}/bench.meh","class TimingBench\n{\npendingName:string\nstepStart:int64\nstepNames:[]string\nstepTimes:[]int64\n#{methods}\n")
# Ruby integers provide an independent unbounded oracle for signed thresholds.
minimum = -(2**63); maximum = 2**63 - 1
spans = [minimum,minimum+1,-9223372036854000001,-9223372036854000000,-1000001,-1000000,-1,0,1,999999,1000000,9223372036853999999,9223372036854000000,maximum]
targets = [minimum,-9223372036855,-9223372036854,-1,0,1,9223372036854,9223372036855,maximum]
def meh(value)
 value == -(2**63) ? 'int64(-9223372036854775807 - 1)' : "int64(#{value})"
end
rows = spans.product(targets).map { |ns,target| "[#{meh(ns)},#{meh(target)},int64(#{ns >= target * 1000000 ? 1 : 0})]" }
File.write("#{output}/thresholds.meh", "@inc test\nfn timingThresholdCases(t:test.Tester)\n{\nfor row = [#{rows.join(",\n")}]\n{\nt.expect(timingBenchmarkTargetReached(row[0],row[1]) == (row[2] != 0),\"signed calibration threshold \" + row[0].str() + \" / \" + row[1].str())\n}\n}\n")
RUBY
for backend in ${MEH_TIMING_BACKENDS:-native llvm}; do
 selection=; linker=--linker=mld
 if [ "$backend" = llvm ]; then selection=llvm; linker=; fi
 if ! env -u MEH_LEAK MEH_BACKEND="$selection" MEH_CACHE_DIR="$cache" "$timeout" -k 5 180 "$compiler" build "$tmp/unit" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib $linker --force -o "$tmp/test" > "$tmp/build.log" 2>&1; then cat "$tmp/build.log" >&2; exit 1; fi
 if ! MEH_LEAK=1 "$timeout" -k 2 15 "$tmp/test" > "$tmp/run.log" 2>&1; then cat "$tmp/run.log" >&2; exit 1; fi
 grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/run.log"
 grep -E '^ok timing policy \([0-9]+ checks\)$' "$tmp/run.log"
 cat "$tmp/run.log" | tail -1
 rm "$tmp/test"
 printf 'Timing policy: %s passed\n' "$backend"
done
