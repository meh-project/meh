#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: cache_identity_test.sh COMPILER [STDLIB] [SOURCE_ROOT]}
stdlib=${2:-"$root/stdlib"}
source_root=${3:-"$root"}
. "$root/tests/toolchain/compiler_fixture_source.sh"
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
case "$source_root" in /*) ;; *) source_root="$PWD/$source_root" ;; esac
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-cache-identity.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Cache identity artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
timeout=$(command -v gtimeout || command -v timeout)
mkdir "$tmp/unit"
cp "$root/tests/toolchain/fixtures/cache_identity/main.meh" "$tmp/unit/main.meh"
cp "$(compiler_fixture_source "$source_root" build/cache/build_hash.meh)" "$tmp/unit/build_hash.meh"
if [ -f "$(compiler_fixture_source "$source_root" platform/host/build_digest_linux.meh)" ]; then cp "$(compiler_fixture_source "$source_root" platform/host/build_digest_linux.meh)" "$tmp/unit/digest.meh"; fi
sed 's/@inc compiler/@inc syntax/' "$(compiler_fixture_source "$source_root" build/cache/build_cache_embeds.meh)" > "$tmp/unit/build_cache_embeds.meh"
# Exercise actual snapshot ownership and key construction; only fixture input
# acquisition and compiler location are controlled by the test.
sed 's/^@mod compiler$/@mod mehc/' "$source_root/mehc/compiler/source_inputs.meh" > "$tmp/unit/source_inputs.meh"
{ printf '@mod mehc\n@inc crypto\n'; sed -n '/^fn cacheCapturedKey(/,/^}/p; /^fn cacheCapturedInputFields(/,/^}/p' "$(compiler_fixture_source "$source_root" build/cache/build_cache_inputs.meh)"; sed -n '/^fn cacheRecordHex(/,/^}/p' "$(compiler_fixture_source "$source_root" build/cache/build_cache_record.meh)"; } > "$tmp/unit/cache_key.meh"
{ printf '@mod mehc\n'; sed -n '/^fn executableContentHash(/,/^}/p' "$(compiler_fixture_source "$source_root" tooling/toolchain/native_tools.meh)"; } > "$tmp/unit/executable.meh"
"$compiler" script --stdlib "${stdlib:-$root/stdlib}" "$root/tests/toolchain/localise_compiler_fixture.meh" "$tmp/unit"
find "$tmp/unit" "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" >> "$tmp/frozen.sha256"
export MEH_CACHE_DIR="${MEH_CACHE_IDENTITY_CACHE:-$tmp/cache}"
for backend in ${MEH_CACHE_IDENTITY_BACKENDS:-native llvm}; do
 selection=; linker=--linker=mld
 if [ "$backend" = llvm ]; then selection=llvm; linker=; fi
 mkdir -p "$tmp/data-$backend/relocated" "$tmp/data-$backend/stdlib-a/mehk" "$tmp/data-$backend/stdlib-b/mehk"
 if ! MEH_BACKEND="$selection" "$timeout" -k 5 180 "$compiler" build "$tmp/unit" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib $linker --force -o "$tmp/test" > "$tmp/build.log" 2>&1; then cat "$tmp/build.log" >&2; exit 1; fi
 if [ "$backend" = native ] && grep -Fq 'generating LLVM IR' "$tmp/build.log"; then cat "$tmp/build.log" >&2; exit 1; fi
 if ! MEH_LEAK=1 "$timeout" -k 2 30 "$tmp/test" "$tmp/data-$backend" > "$tmp/run.log" 2>&1; then cat "$tmp/run.log" >&2; exit 1; fi
 grep -Fxq 'ok cache identity (40 checks)' "$tmp/run.log"
 grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/run.log"
 rm "$tmp/test"
 printf 'Cache identity: %s passed (40 checks, zero leaks)\n' "$backend"
done
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
