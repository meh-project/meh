#!/bin/sh
set -eu
compiler=${1:?usage: darwin_link_config_test.sh COMPILER FROZEN_STDLIB [SOURCE_ROOT]}
stdlib=${2:?frozen standard library required}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
source_root=${3:-"$root"}
. "$root/tests/toolchain/compiler_fixture_source.sh"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-held-link-config.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Held linker configuration artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/unit"
cp "$root/tests/toolchain/fixtures/darwin_link_config/main.meh" "$tmp/unit/main.meh"
sed -e 's/appletools.DeveloperDirectory(/auditDeveloperDirectory(/g' -e 's/appletools.ToolchainDirectories(/auditToolchainDirectories(/g' "$(compiler_fixture_source "$source_root" platform/link/darwin_link_config.meh)" > "$tmp/unit/config.meh"
cp "$(compiler_fixture_source "$source_root" platform/link/darwin_link_description.meh)" "$tmp/unit/description.meh"
cp "$(compiler_fixture_source "$source_root" platform/link/executable_library_paths.meh)" "$tmp/unit/library_paths.meh"
cp "$(compiler_fixture_source "$source_root" build/cache/build_hash.meh)" "$tmp/unit/hash.meh"
if [ -f "$(compiler_fixture_source "$source_root" platform/host/build_digest_linux.meh)" ]; then cp "$(compiler_fixture_source "$source_root" platform/host/build_digest_linux.meh)" "$tmp/unit/digest.meh"; fi
{ printf '@mod mehc\n@inc os\n@inc strings\n@inc crypto\n'; sed -n '/^fn executableContentHash(/,/^}/p' "$(compiler_fixture_source "$source_root" tooling/toolchain/native_tools.meh)"; sed -n '/^fn cacheField(/,/^}/p; /^fn splitColon(/,/^}/p' "$(compiler_fixture_source "$source_root" build/cache/build_cache.meh)"; sed -n '/^fn SortStrings(/,/^}/p' "$source_root/mehc/compiler/a_types.meh"; } > "$tmp/unit/helpers.meh"
sed -n '/^fn isAppleTarget(/,/^}/p; /^fn listContains(/,/^}/p; /^fn canonicalPath(/,/^}/p' "$(compiler_fixture_source "$source_root" build/driver/build_tools.meh)" >> "$tmp/unit/helpers.meh"
# splitColon uses the compiler's existing path separator constant.
printf '@mod mehc\nconst mehPathColon:uint64 = 58\n' > "$tmp/unit/constants.meh"
"$compiler" script --stdlib "${stdlib:-$root/stdlib}" "$root/tests/toolchain/localise_compiler_fixture.meh" "$tmp/unit"
find "$tmp/unit" "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" >> "$tmp/frozen.sha256"
limit=$(command -v gtimeout || command -v timeout)
unset MEH_LEAK MEH_MEMORY_STATS MEH_CORO_STATS MEH_PROFILE_OUTPUT MEH_CORO_TRACE_OUTPUT
for backend in ${MEH_LINK_CONFIG_BACKENDS:-native llvm}; do
 selection=; linker=mld
 if [ "$backend" = llvm ]; then selection=llvm; linker=/usr/bin/ld; fi
 MEH_BACKEND="$selection" MEH_CACHE_DIR="$tmp/cache" "$limit" -k 5 90 "$compiler" build "$tmp/unit" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --linker "$linker" --force -o "$tmp/test" > "$tmp/$backend.build.log" 2>&1 || { cat "$tmp/$backend.build.log" >&2; exit 1; }
 mkdir "$tmp/data-$backend"
 MEH_LEAK=1 "$limit" -k 2 20 "$tmp/test" "$tmp/data-$backend" > "$tmp/$backend.run.log" 2>&1 || { cat "$tmp/$backend.run.log" >&2; exit 1; }
 cat "$tmp/$backend.run.log"
 grep -Fxq 'ok Darwin held link configuration (12 checks)' "$tmp/$backend.run.log"
 grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/$backend.run.log"
done
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
