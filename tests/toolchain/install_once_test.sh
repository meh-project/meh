#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:-"$root/mehc/mehc"}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-install-once.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
mkdir "$tmp/unit"
cp "$root/tests/toolchain/fixtures/install_once.meh" "$tmp/unit/main.meh"
ruby - "$root" "$tmp/unit/production.meh" <<'RUBY'
root, output = ARGV
functions = [['build/driver/build_report.meh', 'reportInstallItem'], ['build/driver/build_commands.meh', 'removeTree'], ['build/driver/build_commands.meh', 'removeTreeEntries'], ['build/publication/build_install.meh', 'installDeclarativeProjects'], ['build/publication/build_install.meh', 'installMehLibraryPaths'], ['build/publication/build_install.meh', 'installBuilt'], ['build/publication/build_install.meh', 'installBuiltOnce'], ['build/publication/build_install.meh', 'installPath'], ['build/publication/build_install_transaction.meh', 'stageInstallPaths'], ['build/publication/build_install_transaction.meh', 'windowsInstallVolume'], ['build/publication/build_install_transaction.meh', 'collectInstallFiles'], ['build/publication/build_install_transaction.meh', 'installTransaction'], ['build/publication/build_install_transaction.meh', 'validateStagedCompiler']].map do |file, name|
	matches = File.read("#{root}/mehc/#{file}").scan(/^fn #{name}\([^\n]*\n\{\n.*?^\}/m)
	abort "expected one #{name}" unless matches.length == 1
	matches.first.gsub("targetimage.ArtifactMatchesTarget(", "artifactMatchesTarget(")
end
stage = File.read("#{root}/mehc/build/publication/build_install_transaction.meh")[/^class WindowsInstallStage\n\{\n.*?^\}/m]
abort "missing WindowsInstallStage" unless stage
File.write(output, "@inc strings\n@inc os\n@inc json\n" + ([stage] + functions).join("\n\n") + "\n")
RUBY
"$compiler" script --stdlib "${stdlib:-$root/stdlib}" "$root/tests/toolchain/localise_compiler_fixture.meh" "$tmp/unit"
"$compiler" build "$tmp/unit" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib -o "$tmp/test" > "$tmp/build.log" 2>&1 || { cat "$tmp/build.log"; exit 1; }
"$tmp/test" > "$tmp/run.log" 2>&1 || { cat "$tmp/run.log"; exit 1; }
grep -Fxq 'INSTALL file: tool -> /opt/meh/bin/tool' "$tmp/run.log"
[ "$(grep -c '^INSTALL ' "$tmp/run.log")" = 1 ]
if grep -Eq 'synthetic-stage|quiet-tool' "$tmp/run.log"; then cat "$tmp/run.log"; exit 1; fi
cat "$tmp/run.log"
if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
	"$compiler" build "$tmp/unit" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib \
		--target windows/amd64 -o "$tmp/test.exe" > "$tmp/windows.log" 2>&1 || { cat "$tmp/windows.log"; exit 1; }
	"$WINDOWS_AMD64_RUNNER" "$tmp/test.exe"
fi
