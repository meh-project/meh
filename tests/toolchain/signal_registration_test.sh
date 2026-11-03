#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:-${MEH:-$root/mehc/mehc}}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-signal-registration.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
mkdir "$tmp/stdlib" "$tmp/stdlib/os"
for entry in "$root"/stdlib/*; do
	[ "$(basename "$entry")" = os ] || ln -s "$entry" "$tmp/stdlib/"
done
# Exercise the real Meh module and native implementation, replacing only the
# syscall/sigaction boundaries for deterministic failures; the handler stays real.
cp "$root"/stdlib/os/*.meh "$tmp/stdlib/os/"
mkdir "$tmp/stdlib/os/asm"
cp "$root"/stdlib/os/asm/*.s "$tmp/stdlib/os/asm/"
cp "$root/tests/toolchain/fixtures/signal_registration/platform.meh" "$tmp/stdlib/os/platform_fixture.meh"
cp "$root/tests/toolchain/fixtures/signal_registration/dispatcher.meh" "$tmp/stdlib/os/fixture.meh"
cp "$root/tests/toolchain/fixtures/signal_registration/native_pipe.meh" "$tmp/stdlib/os/native_fixture.meh"
cp "$root/tests/toolchain/fixtures/signal_registration/main.meh" "$tmp/main.meh"
ruby - "$tmp/stdlib/os" <<'RUBY_EDIT'
base = ARGV.fetch(0)
p = base + '/signal.meh'
s = File.read(p).gsub(/\bsyscall\(/, 'signalFixtureSyscall(').sub('syscallProcessPipe()', 'signalFixturePipe()')
File.write(p, s)
Dir.glob(base + '/signal_*.meh').each do |path|
	s = File.read(path).sub('fn signalPlatformAction(', 'fn signalFixtureRealAction(')
	File.write(path, s)
end
RUBY_EDIT

CC="$tmp/no-c-compiler" CXX="$tmp/no-cxx-compiler" MEH_BACKEND= MEH_CACHE_DIR="$tmp/cache" "$compiler" build "$tmp/main.meh" \
	--stdlib "$tmp/stdlib" --runtime full --static-runtime --static-stdlib \
	-o "$tmp/check" >"$tmp/build.log" 2>&1 \
	|| { cat "$tmp/build.log" >&2; exit 1; }
status=0
for workers in 1 8; do
	for mode in ${MEH_SIGNAL_FIXTURE_CASES:-cleanup cancel-failure reset-failure first-use dispatcher-recovery native-pipe ignore-resume default-resume ignore-resume-failure default-resume-failure disposition-failure}; do
		MEHPROCS=$workers MEH_SIGNAL_REGISTRATION_CASE=$mode \
			perl -e 'alarm 5; exec @ARGV' "$tmp/check" || status=1
	done
done
exit "$status"
