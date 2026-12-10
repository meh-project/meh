#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:-$root/mehc/mehc}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-diagnostics.XXXXXX")
trap 'status=$?; if [ "$status" -eq 0 ]; then rm -rf "$tmp"; else printf "Test artefacts: %s\n" "$tmp" >&2; fi' EXIT HUP INT TERM
export MEH_CACHE_DIR="$tmp/cache" NO_COLOR=1
mkdir "$tmp/errors" "$tmp/warnings" "$tmp/syntax" "$tmp/imported"
mkdir -p "$tmp/grouped/arm64/object"
printf '@mod mehc\n@inc ./arm64/object\n' > "$tmp/grouped/sources.meh"
printf '@mod mehc\nfn code() int64 { ret 1 }\n' > "$tmp/grouped/private.meh"
printf '@mod mehc\nfn Output() int64 { ret code() }\n' > "$tmp/grouped/arm64/object/output.meh"
printf '@mod mehc\nfn InvalidTarget() int64 { ret false }\n' > "$tmp/grouped/arm64/object/target_wasm32.meh"
(
	cd "$tmp/grouped"
	"$compiler" check --stdlib "$root/stdlib" ./arm64/object/output.meh > "$tmp/grouped.log"
)
grep -Fq 'arm64/object/output.meh ok' "$tmp/grouped.log"
printf '@mod mehc\nfn Output() int64 { ret false }\n' > "$tmp/grouped/arm64/object/output.meh"
if "$compiler" check --stdlib "$root/stdlib" "$tmp/grouped/arm64/object/output.meh" > "$tmp/out" 2> "$tmp/grouped.log"; then exit 1; fi
grep -Fq 'arm64/object/output.meh:2:1: error:' "$tmp/grouped.log"
cat >"$tmp/errors/first.meh" <<'MEH'
fn main()
{
	println("{notacolour} %% {danger}")
	println("{othercolour}")
}
MEH
cat >"$tmp/errors/second.meh" <<'MEH'
fn second()
{
	println("{badcolour}")
}
MEH
if "$compiler" check --stdlib "$root/stdlib" "$tmp/errors/second.meh" "$tmp/errors/first.meh" >"$tmp/out" 2>"$tmp/errors.log"; then exit 1; fi
ruby - "$tmp" <<'RUBY'
dir = ARGV[0]
text = File.read("#{dir}/errors.log")
raise 'input order differs' unless text.index('second.meh:3:') < text.index('first.meh:3:')
raise 'source order differs' unless text.index('first.meh:3:') < text.index('first.meh:4:')
raise 'missing literal source' unless text.include?('println("{notacolour} %% {danger}")')
raise 'missing expanded tab/gutter' unless text.include?('> 3 |     println')
raise 'unexpected caret' if text.include?('^')
raise 'missing divider' unless text.scan('----------------------------------------').size == 2
raise 'missing totals' unless text.end_with?("3 errors, 0 warnings\n")
raise 'unexpected ANSI' if text.include?("\e[")
RUBY
ruby - "$compiler" "$root" "$tmp" <<'CHECK'
require 'pty'
require 'io/console'
compiler, root, dir = ARGV
[false, true].each do |no_colour|
	master, slave = PTY.open
	slave.raw!
	pid = Process.spawn({'NO_COLOR' => no_colour ? '' : nil}, compiler, 'check', '--stdlib', "#{root}/stdlib", "#{dir}/errors/first.meh", 1 => "#{dir}/out", 2 => slave)
	slave.close
	text = ''.b
	begin
		loop { text << master.readpartial(65536) }
	rescue EOFError, Errno::EIO
	ensure
		master.close
	end
	Process.wait(pid)
	raise 'invalid input succeeded' if $?.success?
	raise 'diagnostic terminal policy differs' unless text.include?("\e[") == !no_colour
	raise 'source was interpreted as a template' unless text.include?('{notacolour} %% {danger}')
end
CHECK
cat >"$tmp/warnings/main.meh" <<'MEH'
fn idle(arg:int64) {}
fn main()
{
	unused = 1
	println("done")
}
MEH
"$compiler" check --stdlib "$root/stdlib" "$tmp/warnings/main.meh" >"$tmp/out" 2>"$tmp/warnings.log"
grep -Fq 'main.meh:1:1: warning: unused function' "$tmp/warnings.log"
grep -Fq 'main.meh:4:1: warning: unused variable' "$tmp/warnings.log"
if grep -Fq "unused variable 'arg'" "$tmp/warnings.log"; then
	echo 'unused function parameter should not warn' >&2; exit 1
fi
grep -Fxq '0 errors, 2 warnings' "$tmp/warnings.log"
# Callbacks are analysed repeatedly for inference, but each source warning is
# reported once. Different bindings and locations must remain visible.
cat >"$tmp/warnings/repeated.meh" <<'MEH'
@mod app
fn invoke(callback:fn(int64, int64) int64) int64 { ret callback(1, 2) }
fn main()
{
	first = invoke(fn(left:int64, right:int64) int64 { a = 1; b = 2; ret 3 })
	second = invoke(fn(left:int64, right:int64) int64 { a = 1; b = 2; ret 4 })
	println("{} {}", first, second)
}
MEH
"$compiler" check --stdlib "$root/stdlib" "$tmp/warnings/repeated.meh" >"$tmp/out" 2>"$tmp/repeated.log"
ruby - "$tmp/repeated.log" <<'CHECK'
text = File.read(ARGV[0])
reports = text.lines.grep(/: warning:/)
raise 'duplicate warning' unless reports.uniq == reports
raise 'distinct warnings lost' unless reports.size == 4
raise 'source order lost' unless reports[0..1].all? { |r| r.include?(':5:1:') } && reports[2..3].all? { |r| r.include?(':6:1:') }
raise 'entry point warned' if text.include?('unused function')
raise 'incorrect totals' unless text.end_with?("0 errors, 4 warnings\n")
CHECK
cat >"$tmp/syntax/main.meh" <<'MEH'
fn main()
{
	println(1 + )
}
MEH
if "$compiler" check --stdlib "$root/stdlib" "$tmp/syntax/main.meh" >"$tmp/out" 2>"$tmp/syntax.log"; then exit 1; fi
grep -Fq 'main.meh:3:' "$tmp/syntax.log"
grep -Fq '^' "$tmp/syntax.log"
grep -Eq '[1-9][0-9]* errors, 0 warnings$' "$tmp/syntax.log"
if "$compiler" build --stdlib "$root/stdlib" "$tmp/syntax/main.meh" -o "$tmp/invalid" >"$tmp/out" 2>"$tmp/build.log"; then exit 1; fi
grep -Fq 'main.meh:3:' "$tmp/build.log"
grep -Eq '[1-9][0-9]* errors, 0 warnings$' "$tmp/build.log"
if "$compiler" check --stdlib "$root/stdlib" "$tmp/missing.meh" >"$tmp/out" 2>"$tmp/missing.log"; then exit 1; fi
grep -Fxq '1 errors, 0 warnings' "$tmp/missing.log"
# Severity words in literal error data must not reclassify an error.
if "$compiler" '--unknown: warning: {danger} %%' >"$tmp/out" 2>"$tmp/literal.log"; then exit 1; fi
grep -Fxq '1 errors, 0 warnings' "$tmp/literal.log"
grep -Fq '{danger} %%' "$tmp/literal.log"
cat >"$tmp/imported/main.meh" <<'MEH'
@inc ./broken
fn main() {}
MEH
mkdir "$tmp/imported/broken"
printf 'fn Broken() { println("{broken}") }\n' >"$tmp/imported/broken/broken.meh"
if "$compiler" check --stdlib "$root/stdlib" "$tmp/imported/main.meh" >"$tmp/out" 2>"$tmp/imported.log"; then exit 1; fi
grep -Fq 'broken.meh:1:' "$tmp/imported.log"
grep -Fq 'println("{broken}")' "$tmp/imported.log"
grep -Fxq '1 errors, 0 warnings' "$tmp/imported.log"
# A Unicode source line has no guessed byte-to-display caret alignment.
printf 'fn main() { println("é" + ) }\n' >"$tmp/syntax/main.meh"
if "$compiler" check --stdlib "$root/stdlib" "$tmp/syntax/main.meh" >"$tmp/out" 2>"$tmp/unicode.log"; then exit 1; fi
ruby - "$tmp/unicode.log" <<'CHECK'
text = File.read(ARGV[0])
text.split('----------------------------------------').each do |block|
	raise 'Unicode source has a guessed caret' if block.include?('main.meh:1:') && block.include?('^')
end
CHECK
grep -Fq 'println("é" + )' "$tmp/unicode.log"
# Script errors use the same renderer and final totals.
if "$compiler" script --stdlib "$root/stdlib" "$tmp/syntax/main.meh" >"$tmp/out" 2>"$tmp/script.log"; then exit 1; fi
grep -Eq '[1-9][0-9]* errors, 0 warnings$' "$tmp/script.log"
# The warning is emitted before an error at the same source location.
printf 'fn main() { if true { unused = 1 }; missing() }\n' >"$tmp/warnings/main.meh"
if "$compiler" check --stdlib "$root/stdlib" "$tmp/warnings/main.meh" >"$tmp/out" 2>"$tmp/ties.log"; then exit 1; fi
ruby - "$tmp/ties.log" <<'CHECK'
text = File.read(ARGV[0])
raise 'emission order was lost' unless text.index(': warning:') < text.index(': error:')
raise 'mixed totals differ' unless text.end_with?("1 errors, 1 warnings\n")
CHECK
printf 'fn main() {}\n' >"$tmp/warnings/main.meh"
"$compiler" check --stdlib "$root/stdlib" "$tmp/warnings/main.meh" >"$tmp/out" 2>"$tmp/clean.log"
[ ! -s "$tmp/clean.log" ]
grep -Fq ' ok (' "$tmp/out"
# External compiler text stays literal and its own totals are not counted.
mkdir "$tmp/external"
printf 'fn main() {}\n' >"$tmp/external/main.meh"
printf '#error literal {danger} %%%%\n' >"$tmp/external/bad.c"
if "$compiler" build --static-runtime --static-stdlib --stdlib "$root/stdlib" "$tmp/external" -o "$tmp/external-program" >"$tmp/out" 2>"$tmp/external.log"; then exit 1; fi
grep -Fq '{danger} %%' "$tmp/external.log"
grep -Fq -- '----------------------------------------' "$tmp/external.log"
grep -Fxq '1 errors, 0 warnings' "$tmp/external.log"
mkdir "$tmp/batch"
# The batch calls the renderer directly without the analyser adapter.
sed -e '/^@inc compiler$/d' -e '/^fn diagnosticAnalysisFailure/,$d' "$root/mehc/tooling/commands/diagnostics.meh" >"$tmp/batch/diagnostics.meh"
cat >"$tmp/batch/main.meh" <<'MEH'
@mod mehc
@inc syntax
fn endCompilerExecution() {}
fn main()
{
	diagnosticFile("first")
	queueDiagnostic(new syntax.Diagnostic("error", "unlocated first", "", 0, 0, false))
	for line = 2048; line >= 1; line -= 1
	{
		queueDiagnostic(new syntax.Diagnostic("warning", "later column", "second", line, 2, false))
		queueDiagnostic(new syntax.Diagnostic("error", "first arrival", "first", line, 1, false))
		queueDiagnostic(new syntax.Diagnostic("error", "second arrival", "first", line, 1, false))
		queueDiagnostic(new syntax.Diagnostic("warning", "earlier column", "second", line, 1, false))
	}
	queueDiagnostic(new syntax.Diagnostic("warning", "unlocated second", "first", 0, 0, false))
	finishDiagnostics()
}
MEH
"$compiler" build --stdlib "$root/stdlib" --static-runtime --static-stdlib "$tmp/batch" -o "$tmp/batch-test" >"$tmp/batch-build.log" 2>&1
"$tmp/batch-test" 2>"$tmp/batch.log"
ruby - "$tmp/batch.log" <<'CHECK'
expected = (1..2048).flat_map { |line| ["first:#{line}:1: error: first arrival", "first:#{line}:1: error: second arrival"] }
expected.concat((1..2048).flat_map { |line| ["second:#{line}:1: warning: earlier column", "second:#{line}:2: warning: later column"] })
expected.concat(['error: unlocated first', 'first: warning: unlocated second', '4097 errors, 4097 warnings'])
actual = File.readlines(ARGV[0], chomp: true).reject { |line| line.empty? || line == '----------------------------------------' }
raise 'large diagnostic batch differs' unless actual == expected
CHECK
printf 'diagnostic_presentation_test: ok\n'
