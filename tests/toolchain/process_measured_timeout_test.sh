#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: process_measured_timeout_test.sh COMPILER [STDLIB]}
stdlib=${2:-"$root/stdlib"}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
timeout=$(command -v gtimeout || command -v timeout)
tmp=$(mktemp -d /tmp/meh-process-measured-timeout.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Measured timeout artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/unit"
cp "$root/tests/toolchain/fixtures/process_measured_timeout.meh" "$tmp/unit/main.meh"
sed -n '/^fn runtimeRunMeasured(/,/^}/p; /^fn processStatusTerminal(/,/^}/p' "$stdlib/runtime/process.meh" | sed \
	-e 's/runtimeRunMeasured(/proofRunMeasured(/g' -e 's/syscallProcessSpawn(/measuredSpawn(/g' \
	-e 's/rawAlloc(/measuredAlloc(/g' -e 's/rawFree(/measuredFree(/g' \
	-e 's/rawLoad32(/measuredLoad32(/g' -e 's/rawLoad64(/measuredLoad64(/g' \
	-e 's/runtimeMonotonic()/measuredMono()/g' -e 's/processStatusTerminal(/measuredTerminal(/g' -e 's/syscallProcessAbort(/measuredAbort(/g' -e 's/clock()/measuredClock()/g' \
	-e 's/syscall(/measuredSyscall(/g' -e 's/syscallError(/measuredError(/g' \
	-e 's/sleep(/measuredSleep(/g' -e 's/processExitStatus(/measuredExit(/g' \
	-e 's/ProcessUsageRssDivisor/measuredRssDivisor/g' > "$tmp/unit/actual.meh"
export MEH_CACHE_DIR="${MEH_PROCESS_CACHE_DIR:-$tmp/cache}"
for backend in ${MEH_PROCESS_BACKENDS:-native llvm}; do
	selection=; linker=--linker=mld; if [ "$backend" = llvm ]; then selection=llvm; linker=; fi
	if ! MEH_BACKEND="$selection" "$timeout" -k 5 90 "$compiler" build "$tmp/unit" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib $linker --workers 2 --force -o "$tmp/test" > "$tmp/build.log" 2>&1; then cat "$tmp/build.log" >&2; exit 1; fi
	if [ "$backend" = native ] && grep -Fq 'generating LLVM IR' "$tmp/build.log"; then cat "$tmp/build.log" >&2; exit 1; fi
	if ! MEH_LEAK=1 "$timeout" -k 2 15 "$tmp/test" > "$tmp/run.log" 2>&1; then cat "$tmp/run.log" >&2; exit 1; fi
	if ! grep -Fxq 'ok measured process timeout (69 checks)' "$tmp/run.log" || ! grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/run.log"; then cat "$tmp/run.log" >&2; exit 1; fi
	cat "$tmp/run.log"
	rm "$tmp/test"
	printf 'Measured process timeout: %s passed\n' "$backend"
done
ruby - "$stdlib" <<'RUBY'
files = Dir.glob("#{ARGV[0]}/runtime/syscall_*.meh").select { |file| File.read(file).include?('const ProcessUsageRssOffset:') }
abort 'missing RSS ABI metadata' unless files.length == 11
files.each do |file|
	expected = File.basename(file).include?('_darwin_') ? 1024 : 1
	abort "incorrect RSS divisor in #{File.basename(file)}" unless File.read(file).match?(/^const ProcessUsageRssDivisor:int64 = #{expected}$/)
end
puts 'RSS units: 11 target ABI definitions checked'
RUBY
