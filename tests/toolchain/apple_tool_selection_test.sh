#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?fresh compiler required}; stdlib=${2:?frozen standard library required}
receipts=${3:-}
temporary_root=${TMPDIR:-"$root/.bench-work"}; mkdir -p "$temporary_root"
tmp=$(mktemp -d "$temporary_root/meh-apple-tool-selection.XXXXXX")
cleanup() {
	status=$?
	if [ -n "$receipts" ]; then mkdir -p "$receipts"; for f in "$tmp"/*.log "$tmp"/*.sha256; do [ ! -f "$f" ] || cp "$f" "$receipts/"; done; fi
	if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Apple tool selection artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/unit"
cp "$root/tests/toolchain/fixtures/apple_tool_selection_unit.meh" "$tmp/unit/main.meh"
{ printf '@mod mehc\n@inc strings\n'; sed -n '/^fn requiredExecutable(/,/^}/p; /^fn nativeHostedAMD64Tools(/,/^}/p; /^fn nativeHostedARM64Tools(/,/^}/p; /^fn nativeELFDriverProvidesTarget(/,/^}/p; /^fn nativeCompiler(/,/^}/p; /^fn resolveAppleCompilerLauncher(/,/^}/p' "$root/mehc/tooling/toolchain/native_tools.meh"; sed -n '/^fn amd64HostedTarget(/,/^}/p' "$root/mehc/amd64/object/amd64_hosted_executable.meh"; sed -n '/^fn requiredLlvmTool(/,/^}/p; /^fn targetLinkerName(/,/^}/p; /^fn requiredLinker(/,/^}/p; /^fn knownDarwinLinker(/,/^}/p; /^fn resolveAppleLinkerLauncher(/,/^}/p; /^fn resolveAppleToolLauncher(/,/^}/p' "$root/mehc/tooling/toolchain/llvm_tools.meh" | sed 's/appletools.Tool(/fixtureAppleTool(/'; sed -n '/^fn stripTool(/,/^}/p; /^fn nativeAssemblyArguments(/,/^}/p' "$root/mehc/platform/link/darwin_utilities.meh"; } > "$tmp/unit/selection.meh"
# Rebase production OS dependencies onto the controlled launcher stubs.
sed -i '' 's/os\.//g' "$tmp/unit/selection.meh"
"$compiler" script --stdlib "${stdlib:-$root/stdlib}" "$root/tests/toolchain/localise_compiler_fixture.meh" "$tmp/unit"
find "$tmp/unit" "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" >> "$tmp/frozen.sha256"
shasum -a 256 "$0" "$root/tests/toolchain/fixtures/apple_tool_selection_unit.meh" "$root/mehc/build/driver/build_tool_inputs.meh" "$root/mehc/tooling/toolchain/native_tools.meh" "$root/mehc/tooling/toolchain/llvm_tools.meh" "$root/mehc/platform/link/darwin_utilities.meh" > "$tmp/repository.sha256"
limit=$(command -v gtimeout || command -v timeout)
unset MEH_LEAK
MEH_BACKEND= MEH_CACHE_DIR="$tmp/cache" "$limit" -k 5 90 "$compiler" build "$tmp/unit" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --linker=mld -o "$tmp/test" > "$tmp/build.log" 2>&1 || { cat "$tmp/build.log" >&2; exit 1; }
MEH_LEAK=1 "$limit" -k 2 20 "$tmp/test" > "$tmp/run.log" 2>&1 || { cat "$tmp/run.log" >&2; exit 1; }
cat "$tmp/run.log"
grep -Fxq 'ok Apple tool selection (62 checks)' "$tmp/run.log"
grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/run.log"
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
shasum -a 256 -c "$tmp/repository.sha256" > "$tmp/repository.verify.log"
