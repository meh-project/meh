#!/bin/sh
set -eu
compiler=${1:?usage: cache_captured_inputs_test.sh COMPILER FROZEN_STDLIB}
stdlib=${2:?frozen standard library required}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-cache-captured.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$tmp"; else printf 'Captured cache artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/unit" "$tmp/data"
cp "$root/tests/toolchain/fixtures/cache_captured_inputs.meh" "$tmp/unit/main.meh"
sed -e 's/^@mod compiler$/@mod mehc/' -e 's/os.ReadfileBytes(/capturedReadfileBytes(/g' -e 's/os.ReadfileBytesInfo(/capturedReadfileBytesInfo(/g' "$root/mehc/compiler/source_inputs.meh" > "$tmp/unit/source_inputs.meh"
sed '/^@inc compiler$/d; /^fn capturedBuildSourcePaths(/,$d' "$root/mehc/build/cache/build_cache_inputs.meh" > "$tmp/unit/identity.meh"
cp "$root/mehc/build/cache/build_hash.meh" "$tmp/unit/hash.meh"
cp "$root/mehc/platform/host/build_digest_linux.meh" "$tmp/unit/digest.meh"
{ printf '@mod mehc\n'; sed -n '/^fn cacheRecordHex(/,/^}/p' "$root/mehc/build/cache/build_cache_record.meh"; sed -n '/^fn cacheField(/,/^}/p' "$root/mehc/build/cache/build_cache.meh"; sed -n '/^fn SortStrings(/,/^}/p' "$root/mehc/compiler/a_types.meh"; } > "$tmp/unit/validation.meh"
"$compiler" script --stdlib "${stdlib:-$root/stdlib}" "$root/tests/toolchain/localise_compiler_fixture.meh" "$tmp/unit"
find "$tmp/unit" "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" >> "$tmp/frozen.sha256"
limit=$(command -v gtimeout || command -v timeout)
unset MEH_LEAK MEH_MEMORY_STATS MEH_CORO_STATS MEH_PROFILE_OUTPUT MEH_CORO_TRACE_OUTPUT
MEH_CACHE_DIR="$tmp/cache" "$limit" -k 5 90 "$compiler" build "$tmp/unit" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --linker=mld -o "$tmp/check" > "$tmp/build.log" 2>&1 || { cat "$tmp/build.log" >&2; exit 1; }
MEH_LEAK=1 "$limit" -k 2 15 "$tmp/check" "$tmp/data" > "$tmp/stdout" 2> "$tmp/stderr" || { cat "$tmp/stdout" "$tmp/stderr" >&2; exit 1; }
cat "$tmp/stdout" "$tmp/stderr"
grep -Eq '^ok captured cache inputs \([0-9]+ checks\)$' "$tmp/stdout"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"
cmp "$tmp/expected.stderr" "$tmp/stderr"
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
