#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?fresh compiler required}; stdlib=${2:?frozen standard library required}
temporary_root=${TMPDIR:-"$root/.bench-work"}; mkdir -p "$temporary_root"
tmp=$(mktemp -d "$temporary_root/meh-tool-inputs.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Tool input artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/unit"
cp "$root/mehc/build_tool_inputs.meh" "$tmp/unit/inputs.meh"
cp "$root/mehc/build_hash.meh" "$tmp/unit/hash.meh"
cp "$root/mehc/build_digest_linux.meh" "$tmp/unit/digest.meh"
cp "$root/tests/toolchain/fixtures/build_tool_inputs_unit.meh" "$tmp/unit/main.meh"
{ printf '@mod mehc\n@inc os\n@inc crypto\n'; sed -n '/^fn executableContentHash(/,/^}/p' "$root/mehc/native_tools.meh"; sed -n '/^fn moduleDigest(/,/^}/p' "$root/mehc/module_dist.meh"; } > "$tmp/unit/content.meh"
{ printf '@mod mehc\n@inc strings\n'; sed -n '/^fn executableIdentity(/,/^}/p' "$root/mehc/native_tools.meh"; sed -n '/^class OptimisationPolicy$/,/^}/p; /^fn optimisationPolicy(/,/^}/p; /^fn hasSanitizer(/,/^}/p' "$root/mehc/build_tools.meh"; sed -n '/^fn llvmStackFeedbackIdentity(/,/^}/p; /^fn feedbackArch(/,/^}/p' "$root/mehc/build_stackfeedback.meh"; } > "$tmp/unit/feedback.meh"
ruby "$root/tests/toolchain/localise_compiler_fixture.rb" "$tmp/unit"
find "$tmp/unit" "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" >> "$tmp/frozen.sha256"
limit=$(command -v gtimeout || command -v timeout)
unset MEH_LEAK
MEH_BACKEND= MEH_CACHE_DIR="$tmp/cache" "$limit" -k 5 90 "$compiler" build "$tmp/unit" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --linker=mld -o "$tmp/test" > "$tmp/build.log" 2>&1 || { cat "$tmp/build.log" >&2; exit 1; }
MEH_TOOL_INPUT_PATH="$tmp/tool" MEH_LEAK=1 "$limit" -k 2 20 "$tmp/test" > "$tmp/run.log" 2>&1 || { cat "$tmp/run.log" >&2; exit 1; }
cat "$tmp/run.log"
grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/run.log"
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
