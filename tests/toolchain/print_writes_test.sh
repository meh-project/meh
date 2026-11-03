#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:-$root/mehc/mehc}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-print-writes.XXXXXX")
trap 'status=$?; if [ "$status" -eq 0 ]; then rm -rf "$tmp"; else printf "Test artefacts: %s\n" "$tmp" >&2; fi' EXIT HUP INT TERM
export MEH_CACHE_DIR="$tmp/cache" MEHPROCS=1
mkdir "$tmp/program"
cat >"$tmp/program/main.meh" <<'MEH'
@inc strings
extern fn startInterrupts() int64
extern fn stopInterrupts() int64
fn main() int64
{
	text = strings.Repeat("A\0B", 1048576)
	if startInterrupts() != 0 { ret 2 }
	print("{}", text)
	eprint("{}", text)
	if stopInterrupts() == 0 { ret 3 }
	ret 0
}
MEH
cat >"$tmp/program/interrupts.c" <<'C'
#include <signal.h>
#include <stdint.h>
#include <sys/time.h>
static volatile sig_atomic_t interrupted;
static void interrupt_write(int signo) { (void)signo; ++interrupted; }
int64_t startInterrupts(void) {
	struct sigaction action = {0};
	action.sa_handler = interrupt_write;
	sigemptyset(&action.sa_mask);
	if (sigaction(SIGALRM, &action, 0) != 0) return -1;
	struct itimerval timer = {{0, 1000}, {0, 1000}};
	return setitimer(ITIMER_REAL, &timer, 0);
}
int64_t stopInterrupts(void) {
	struct itimerval timer = {{0, 0}, {0, 0}};
	setitimer(ITIMER_REAL, &timer, 0);
	return interrupted;
}
C
# The current source escape grammar has no \0 escape. Place literal NUL bytes
# in the fixture so both static and dynamically formatted writes are tested.
ruby - "$tmp/program/main.meh" <<'BINARY'
path = ARGV[0]
File.binwrite(path, File.binread(path).gsub('\\0', "\0"))
BINARY
for backend in direct llvm; do
	if [ "$backend" = llvm ]; then export MEH_BACKEND=llvm; else unset MEH_BACKEND; fi
	"$compiler" build --stdlib "$root/stdlib" "$tmp/program" -o "$tmp/$backend" --force >"$tmp/build.out" 2>"$tmp/build.err" || { cat "$tmp/build.err" >&2; exit 1; }
	ruby - "$tmp/$backend" <<'RUBY'
require 'timeout'
executable = ARGV[0]
expected = "A\0B".b * 1048576
out_read, out_write = IO.pipe
err_read, err_write = IO.pipe
pid = Process.spawn(executable, 1 => out_write, 2 => err_write)
out_write.close
err_write.close
readers = [out_read, err_read].map do |pipe|
  Thread.new do
    result = ''.b
    begin
      loop do
        result << pipe.readpartial(4096)
        sleep 0.001 # Keep writes blocked while the timer interrupts them.
      end
    rescue EOFError
      result
    ensure
      pipe.close
    end
  end
end
Timeout.timeout(60) do
  readers.each { |reader| raise 'partial or corrupt output' unless reader.value == expected }
  Process.wait(pid)
end
raise 'write failed or timer never interrupted' unless $?.success?
RUBY
done
printf 'print_writes_test: ok\n'
