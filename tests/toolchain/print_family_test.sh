#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:-$root/mehc/mehc}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-print-family.XXXXXX")
trap 'status=$?; if [ "$status" -eq 0 ]; then rm -rf "$tmp"; else printf "Test artefacts: %s\n" "$tmp" >&2; fi' EXIT HUP INT TERM
export MEH_CACHE_DIR="$tmp/cache"
mkdir "$tmp/program"
cat >"$tmp/program/main.meh" <<'MEH'
fn main()
{
	print()
	println()
	eprint()
	eprintln()
	println(42)
	eprintln(false)
	println("{{}} %% {}", "{danger}%")
	eprintln("{{}} %% {}", "{warning}%")
	template = "{:04d} {:.2f} {}"
	println(template, 7, 1.25, true)
	eprintln(template, 7, 1.25, true)
	println(["a", "b\t"])
	eprintln("{}", [[1, 2], [3]])
	println("{}", map[string]int64{"b":2, "a":1})
	println("{}", format("{{}} {} %%", 9))
	eprint("A\0B")
	print("A\0B")
	println("{}", "C\0D")
	eprintln("{}", "C\0D")
	println("{danger}out{@}")
	eprintln("{warning}err{@}")
}
MEH
# The current source escape grammar has no \0 escape. Place literal NUL bytes
# in the fixture so both static and dynamically formatted writes are tested.
ruby - "$tmp/program/main.meh" <<'BINARY'
path = ARGV[0]
File.binwrite(path, File.binread(path).gsub('\\0', "\0"))
BINARY
for backend in direct llvm; do
	if [ "$backend" = llvm ]; then export MEH_BACKEND=llvm; else unset MEH_BACKEND; fi
	"$compiler" build --stdlib "$root/stdlib" "$tmp/program" -o "$tmp/$backend" --force >"$tmp/build.out" 2>"$tmp/build.err" || { cat "$tmp/build.err" >&2; exit 1; }
	"$tmp/$backend" >"$tmp/$backend.out" 2>"$tmp/$backend.err"
done
unset MEH_BACKEND
"$compiler" script --stdlib "$root/stdlib" "$tmp/program/main.meh" >"$tmp/script.out" 2>"$tmp/script.err"
for stream in out err; do
	cmp "$tmp/direct.$stream" "$tmp/llvm.$stream"
	cmp "$tmp/direct.$stream" "$tmp/script.$stream"
done
# Test descriptors independently with one destination on a PTY and the other
# on a pipe/file. Ruby's PTY support also lets us disable newline translation.
ruby - "$tmp" "$compiler" "$root" <<'RUBY'
require 'pty'
require 'io/console'
require 'timeout'
dir, compiler, root = ARGV
expected_out = "\n42\n{} % {danger}%\n0007 1.25 true\n[\"a\", \"b\\t\"]\n{\"a\": 1, \"b\": 2}\n{} 9 %\nA\0BC\0D\nout\n".b
expected_err = "\nfalse\n{} % {warning}%\n0007 1.25 true\n[[1, 2], [3]]\nA\0BC\0D\nerr\n".b
raise 'stdout bytes differ' unless File.binread("#{dir}/direct.out") == expected_out
raise 'stderr bytes differ' unless File.binread("#{dir}/direct.err") == expected_err
commands = [["#{dir}/direct"], ["#{dir}/llvm"], [compiler, 'script', '--stdlib', "#{root}/stdlib", "#{dir}/program/main.meh"]]
commands.each do |command|
  [1, 2].each do |terminal_fd|
    [false, true].each do |no_color|
      master, slave = PTY.open
      slave.raw!
      other_fd = terminal_fd == 1 ? 2 : 1
      redirected = "#{dir}/redirected"
      env = {'NO_COLOR' => no_color ? '' : nil}
      pid = Process.spawn(env, *command, terminal_fd => slave, other_fd => redirected)
      slave.close
      terminal = ''.b
      begin
        Timeout.timeout(60) { loop { terminal << master.readpartial(65536) } }
      rescue EOFError, Errno::EIO
      ensure
        master.close
      end
      Process.wait(pid)
      raise "command failed: #{command}" unless $?.success?
      raise 'redirected stream contains ANSI' if File.binread(redirected).include?("\e[")
      raise 'terminal colour policy differs' unless terminal.include?("\e[") == !no_color
    end
  end
end
# Pipes preserve exact large output; closed descriptors must terminate non-zero.
commands.first(2).each do |command|
  pid = Process.spawn(*command, 1 => :close, 2 => "#{dir}/closed.err")
  Process.wait(pid)
  raise 'closed stdout succeeded' if $?.success?
  raise 'missing write failure' unless File.read("#{dir}/closed.err").include?('print write failed')
  pid = Process.spawn(*command, 1 => "#{dir}/closed.out", 2 => :close)
  Process.wait(pid)
  raise 'closed stderr succeeded' if $?.success?
  raise 'failure redirected to stdout' if File.read("#{dir}/closed.out").include?('print write failed')
  read_pipe, write_pipe = IO.pipe
  read_pipe.close
  previous = Signal.trap('PIPE', 'DEFAULT')
  pid = Process.spawn(*command, 1 => write_pipe, 2 => "#{dir}/pipe.err")
  Signal.trap('PIPE', previous)
  write_pipe.close
  Process.wait(pid)
  raise 'default SIGPIPE handling changed' unless $?.signaled? && $?.termsig == Signal.list['PIPE']
end
RUBY
printf 'print_family_test: ok\n'
