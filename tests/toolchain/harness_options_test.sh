#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: harness_options_test.sh COMPILER [STDLIB]}
stdlib=${2:-"$root/stdlib"}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-harness-options.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Harness option artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
timeout=$(command -v gtimeout || command -v timeout)
mkdir "$tmp/unit" "$tmp/suite"
cp -R "$stdlib" "$tmp/stdlib"
stdlib="$tmp/stdlib"
cp "$root/tests/toolchain/fixtures/harness_options/main.meh" "$tmp/unit/main.meh"
cp "$root/tests/toolchain/fixtures/harness_options/spies.meh" "$tmp/unit/spies.meh"
cp "$root/mehc/tooling/commands/testcmd_process.meh" "$tmp/unit/process.meh"
ruby - "$root/mehc/cli.meh" "$root/mehc/tooling/commands/testcmd.meh" "$tmp/unit" "$root/mehc/tooling/commands/testcmd_process.meh" <<'RUBY'
spies = File.read(ARGV[3])
{
 'executeHarness(' => 'executeHarnessSpied(', 'stopHarnessChild(' => 'stopHarnessChildSpied(',
 'child:process.Process' => 'child:AuditChild', 'process.New(' => 'auditNew(',
 'os.Spawn(' => 'auditSpawn(', 'os.Waitpid(' => 'auditWaitpid(',
 'clock(' => 'auditClock(', 'sleep(' => 'auditSleep('
}.each { |boundary, spy| spies = spies.gsub(boundary, spy) }
File.write(ARGV[2] + '/process_spied.meh', spies)
cli = File.read(ARGV[0])
functions = %w[addHarnessFlags fillHarness harnessInt].map do |name|
  cli[/^fn #{name}\(.*?^\}/m] or abort "missing #{name}"
end
File.write(ARGV[2] + '/options.meh', "@mod mehc\n" + functions.join("\n") + "\n")
module_runner = File.read(ARGV[1])[/^fn runHarnessModule\(.*?^\}/m] or abort 'missing runHarnessModule'
module_runner = module_runner.gsub('parseSource(', 'auditParseSource(').gsub('buildItems(', 'auditBuildItems(').gsub('executeHarness(', 'auditExecuteHarness(')
File.write(ARGV[2] + '/module_runner.meh', "@mod mehc\n" + module_runner + "\n")
runner = File.read(ARGV[1])[/^fn runnerMain\(.*?^\}/m] or abort 'missing runnerMain'
File.write(ARGV[2] + '/runner.meh', "@mod mehc\n" + runner + "\n")
RUBY
cat > "$tmp/child.sh" <<'CHILD'
case "$1" in
 success) printf 'SUCCESS_RUN\n' ;;
 failure) printf 'FAILURE_RUN\n'; exit 7 ;;
 signal) kill -TERM $$ ;;
 status124) exit 124 ;;
 stopped) kill -STOP $$ ;;
 descendant) (sleep .25; printf survived > "$2") & wait ;;
 slow) sleep .06 ;;
esac
CHILD
cat > "$tmp/suite/tests.meh" <<'MEH'
@inc test
mut Calls:int64
fn testFresh(t:test.Tester)
{
	t.expect(t.checks == 0, "fresh holder")
	Calls += 1
	println("FRESH {}", Calls)
}
fn testOther(t:test.Tester) { t.expect(t.checks == 0, "another fresh holder") }
MEH
export MEH_CACHE_DIR="$tmp/cache"
for backend in native llvm; do
 selection=; if [ "$backend" = llvm ]; then selection=llvm; fi
"$compiler" script --stdlib "${stdlib:-$root/stdlib}" "$root/tests/toolchain/localise_compiler_fixture.meh" "$tmp/unit"
 if ! MEH_BACKEND="$selection" "$timeout" -k 5 90 "$compiler" build "$tmp/unit" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --force -o "$tmp/unit-bin" > "$tmp/build.log" 2>&1; then cat "$tmp/build.log" >&2; exit 1; fi
 if [ "$backend" = native ] && grep -Fq 'generating LLVM IR' "$tmp/build.log"; then cat "$tmp/build.log" >&2; exit 1; fi
 if ! MEH_LEAK=1 "$timeout" -k 2 15 "$tmp/unit-bin" execute "$tmp/child.sh" "$tmp/survived" > "$tmp/run.log" 2>&1; then cat "$tmp/run.log" >&2; exit 1; fi
 grep -Fxq 'ok harness execution (45 checks)' "$tmp/run.log"
 grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/run.log"
 [ "$(grep -Fc SUCCESS_RUN "$tmp/run.log")" = 6 ]
 [ "$(grep -Fc FAILURE_RUN "$tmp/run.log")" = 6 ]
 for spec in '0 0' '1 -1' '1 9223372036854776' '-1 0'; do
  set -- $spec
  status=0
  "$tmp/unit-bin" options --count "$1" --timeout "$2" > "$tmp/options.log" 2>&1 || status=$?
  [ "$status" = 1 ]
  grep -Eq 'must be positive|must be from' "$tmp/options.log"
 done
 for option in count timeout; do
  status=0
  "$tmp/unit-bin" options "--$option" invalid > "$tmp/options.log" 2>&1 || status=$?
  [ "$status" = 1 ]
 done
 "$tmp/unit-bin" options --count 3 --timeout 9223372036854775 > "$tmp/options.log" 2>&1
 grep -Fxq 'options 3 9223372036854775000' "$tmp/options.log"
 "$tmp/unit-bin" generate "$tmp/suite/main.meh" 3
 if ! MEH_BACKEND="$selection" "$timeout" -k 5 90 "$compiler" build "$tmp/suite" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --force -o "$tmp/suite-bin" > "$tmp/suite-build.log" 2>&1; then cat "$tmp/suite-build.log" >&2; exit 1; fi
 MEH_LEAK=1 "$tmp/suite-bin" -q > "$tmp/suite.log" 2>&1
 grep -Fxq 'ok: 6 tests passed' "$tmp/suite.log"
 grep -Fxq 'FRESH 3' "$tmp/suite.log"
 grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/suite.log"

 "$tmp/unit-bin" generate "$tmp/suite/main.meh" 256
 cat > "$tmp/suite/tests.meh" <<'MEH'
@inc test
fn testFresh(t:test.Tester) { t.expect(true, "pass") }
fn testOther(t:test.Tester) { t.expect(false, "one"); t.expect(false, "two") }
MEH
 if ! MEH_BACKEND="$selection" "$timeout" -k 5 90 "$compiler" build "$tmp/suite" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --force -o "$tmp/suite-bin" > "$tmp/suite-build.log" 2>&1; then cat "$tmp/suite-build.log" >&2; exit 1; fi
 status=0
 "$tmp/suite-bin" -q > "$tmp/failures.log" 2>&1 || status=$?
 [ "$status" = 255 ]
 grep -Fxq 'FAIL: 256 of 512 tests failed' "$tmp/failures.log"
 # Restore the passing suite for the next backend.
 cat > "$tmp/suite/tests.meh" <<'MEH'
@inc test
mut Calls:int64
fn testFresh(t:test.Tester) { t.expect(t.checks == 0, "fresh holder"); Calls += 1; println("FRESH {}", Calls) }
fn testOther(t:test.Tester) { t.expect(t.checks == 0, "another fresh holder") }
MEH
 rm "$tmp/unit-bin" "$tmp/suite-bin"

 printf 'Harness options: %s passed (45 execution checks, CLI bounds, generated repetition; zero leaks)\n' "$backend"
done
