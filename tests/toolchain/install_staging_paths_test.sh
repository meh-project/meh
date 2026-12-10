#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: install_staging_paths_test.sh COMPILER [STDLIB]}
stdlib=${2:-"$root/stdlib"}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-install-staging-paths.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Install staging artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
timeout=$(command -v gtimeout || command -v timeout)
mkdir "$tmp/unit"
cp "$root/tests/toolchain/fixtures/install_staging_paths.meh" "$tmp/unit/main.meh"
ruby - "$root" "$tmp/unit/production.meh" <<'RUBY'
root, output = ARGV
functions = [['build/publication/build_install_transaction.meh', 'stageInstallPaths'], ['build/publication/build_install_transaction.meh', 'windowsInstallVolume'], ['build/publication/build_install.meh', 'installPath'], ['build/publication/build_install.meh', 'safeInstallDestination'], ['build/publication/build_install.meh', 'copyDeclarativeScripts'], ['build/publication/build_install.meh', 'copyDeclarativeCategory']].map do |file, name|
	matches = File.read("#{root}/mehc/#{file}").scan(/^fn #{name}\([^\n]*\n\{\n.*?^\}/m)
	abort "expected one #{name}" unless matches.length == 1
	matches.first
end
source = functions.join("\n\n")
source = source.gsub('copyPath(', 'auditCopy(').gsub('reportInstallItem(', 'auditReport(').gsub('diagnosticMessage(', 'auditDiagnostic(')
File.write(output, "@inc os\n@inc json\n@inc strings\n" + source + "\n")
RUBY
export MEH_CACHE_DIR="$tmp/cache"
for backend in native llvm; do
	selection=; if [ "$backend" = llvm ]; then selection=llvm; fi
"$compiler" script --stdlib "${stdlib:-$root/stdlib}" "$root/tests/toolchain/localise_compiler_fixture.meh" "$tmp/unit"
	if ! MEH_BACKEND="$selection" "$timeout" -k 5 90 "$compiler" build "$tmp/unit" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --force -o "$tmp/test" > "$tmp/build.log" 2>&1; then cat "$tmp/build.log" >&2; exit 1; fi
	if [ "$backend" = native ] && grep -Fq 'generating LLVM IR' "$tmp/build.log"; then cat "$tmp/build.log" >&2; exit 1; fi
	if ! MEH_LEAK=1 "$timeout" -k 2 15 "$tmp/test" > "$tmp/run.log" 2>&1; then cat "$tmp/run.log" >&2; exit 1; fi
	if ! grep -Fxq 'ok install staging paths (141 checks)' "$tmp/run.log" || ! grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/run.log"; then cat "$tmp/run.log" >&2; exit 1; fi
	rm "$tmp/test"
	printf 'Install staging paths: %s passed (141 checks, zero leaks)\n' "$backend"
done
