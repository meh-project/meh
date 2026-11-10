#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: cli_operand_errors_test.sh COMPILER [STDLIB]}
stdlib=${2:-"$root/stdlib"}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-cli-operand-errors.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'CLI operand error artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
timeout=$(command -v gtimeout || command -v timeout)
mkdir -p "$tmp/unit" "$tmp/good" "$tmp/mixed/ignored" "$tmp/empty"
printf '%s\n' 'fn healthy(value:int64) int64 { ret value }' > "$tmp/good/healthy.meh"
cp "$tmp/good/healthy.meh" "$tmp/mixed/healthy.meh"
printf 'fn broken(\n' > "$tmp/mixed/bad.meh"
printf 'fn broken(\n' > "$tmp/mixed/ignored/nested.meh"
printf 'fn broken(\n' > "$tmp/mixed/notes.txt"
cp "$root/tests/toolchain/fixtures/cli_operand_errors/main.meh" "$tmp/unit/main.meh"
# Keep real command/parser/classification code; replace only effect boundaries.
ruby - "$root/mehc/cli.meh" "$root/mehc/testify.meh" "$root/mehc/check.meh" "$tmp/unit" <<'RUBY'
cli = File.read(ARGV[0])
start = cli.index("\tdist = new args.Command(\"dist\"")
abort 'dist command registration was not found' unless start
finish = cli.index("\troot.addCommand(dist)", start)
abort 'dist command registration was not found' unless start && finish
command = cli[start...finish + "\troot.addCommand(dist)".length]
{
	'os.Exists(' => 'auditExists(', 'diagnosticMessage(' => 'auditDiagnosticMessage(',
	'diagnosticExit(' => 'auditExit(', 'cmdDist(' => 'auditCompilerDist(',
	'cmdModuleDist(' => 'auditModuleDist('
}.each { |effect, spy| command = command.gsub(effect, spy) }
File.write(ARGV[3] + '/dist.meh', "@mod mehc\nfn buildDistProof() args.Command\n{\n\troot = new args.Command(\"mehc\", \"probe\")\n" + command + "\n\tret root\n}\n")
testify = File.read(ARGV[1]).gsub('diagnosticMessage(', 'auditDiagnosticMessage(')
File.write(ARGV[3] + '/testify.meh', testify)
parser = File.read(ARGV[2])[/^fn parseSourceFor\(.*?^\}/m]
abort 'parseSourceFor was not found' unless parser
parser = parser.gsub('diagnosticFile(', 'auditDiagnosticFile(').gsub('queueDiagnostic(', 'auditQueueDiagnostic(')
File.write(ARGV[3] + '/parser.meh', "@mod mehc\n" + parser + "\n")
RUBY
export MEH_CACHE_DIR="$tmp/cache"
for backend in native llvm; do
	selection=; if [ "$backend" = llvm ]; then selection=llvm; fi
ruby "$root/tests/toolchain/localise_compiler_fixture.rb" "$tmp/unit"
	if ! MEH_BACKEND="$selection" "$timeout" -k 5 90 "$compiler" build "$tmp/unit" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --force -o "$tmp/test" > "$tmp/build.log" 2>&1; then cat "$tmp/build.log" >&2; exit 1; fi
	if [ "$backend" = native ] && grep -Fq 'generating LLVM IR' "$tmp/build.log"; then cat "$tmp/build.log" >&2; exit 1; fi
	if ! MEH_LEAK=1 "$timeout" -k 2 15 "$tmp/test" "$tmp/good" "$tmp/mixed" "$tmp/mixed/bad.meh" "$tmp/missing.meh" "$tmp/empty" > "$tmp/run.log" 2>&1; then cat "$tmp/run.log" >&2; exit 1; fi
	if ! grep -Fxq 'ok CLI operand and directory errors (33 checks)' "$tmp/run.log" || ! grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/run.log" || [ "$(grep -Fc 'testify: 1 functions, 1 testable' "$tmp/run.log")" != 2 ] || grep -Eq 'testify:.*-[0-9]+ testable' "$tmp/run.log"; then cat "$tmp/run.log" >&2; exit 1; fi
	rm "$tmp/test"
	printf 'CLI operand errors: %s passed (33 checks, zero leaks)\n' "$backend"
done
