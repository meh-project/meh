#!/bin/sh
set -eu
compiler=${1:?usage: library_output_paths_test.sh COMPILER FROZEN_STDLIB [native|llvm]}
stdlib=${2:?frozen standard library required}
backend=${3:-native}
case "$backend" in native) selection=; linker=mld ;; llvm) selection=llvm; linker=/usr/bin/ld ;; *) exit 2 ;; esac
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-library-output-paths.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$tmp"; else printf 'Library output path artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/unit" "$tmp/data" "$tmp/source"
cp "$root/tests/toolchain/fixtures/library_output_paths/main.meh" "$tmp/unit/main.meh"
cp "$root/mehc/build_output_paths.meh" "$tmp/unit/paths.meh"
{ printf '@mod mehc\n@inc io\n'; sed -n '/^fn dirOf(/,/^}/p; /^fn stemName(/,/^}/p; /^fn libraryNameFromOutput(/,/^}/p' "$root/mehc/build_tools.meh"; sed -n '/^fn writeLibraryHeader(/,/^}/p' "$root/mehc/build_library_publication.meh" | sed -e 's/= os.Rename(/= auditHeaderRename(/' -e 's/nano()/int64(1)/'; sed -n '/^fn writeArtifactFile(/,/^}/p; /^fn writeArtifactTemporary(/,/^}/p' "$root/mehc/build_cache.meh" | sed 's/= os.CreateTemp(/= auditHeaderCreateTemp(/'; } > "$tmp/unit/publisher.meh"
printf '@mod output_paths\nfn Value() int64 { ret 17 }\n' > "$tmp/source/main.meh"
ruby "$root/tests/toolchain/localise_compiler_fixture.rb" "$tmp/unit"
find "$tmp/unit" "$tmp/source" "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" >> "$tmp/frozen.sha256"
export MEH_CACHE_DIR="$tmp/cache"
unset MEH_LEAK MEH_MEMORY_STATS MEH_CORO_STATS MEH_PROFILE_OUTPUT MEH_CORO_TRACE_OUTPUT
limit=$(command -v gtimeout || command -v timeout)
MEH_BACKEND="$selection" "$limit" -k 5 90 "$compiler" build "$tmp/unit" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --linker "$linker" -o "$tmp/test" > "$tmp/unit-build.log" 2>&1 || { cat "$tmp/unit-build.log" >&2; exit 1; }
MEH_LEAK=1 "$limit" -k 2 15 "$tmp/test" "$tmp/data" > "$tmp/unit-run.log" 2>&1 || { cat "$tmp/unit-run.log" >&2; exit 1; }
cat "$tmp/unit-run.log"
grep -Fxq 'ok library output paths (32 checks)' "$tmp/unit-run.log"
grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/unit-run.log"
build() { MEH_BACKEND="$selection" "$limit" -k 5 90 "$compiler" build "$tmp/source" --stdlib "$stdlib" --runtime none --shared-runtime embedded --static-stdlib --linker "$linker" -o "$1" --force; }
for name in collision.h collision.H; do
 printf 'previous image\n' > "$tmp/$name"
 shasum -a 256 "$tmp/$name" > "$tmp/previous.sha256"
 if build "$tmp/$name" > "$tmp/collision.log" 2>&1; then cat "$tmp/collision.log" >&2; exit 1; fi
 grep -Fq 'library output conflicts with generated header' "$tmp/collision.log"
 shasum -a 256 -c "$tmp/previous.sha256" > "$tmp/previous.verify.log"
done
# A distinct unconventional output remains allowed; its generated header has
# a different name and cannot clobber the archive.
build "$tmp/libdistinct.h" > "$tmp/distinct.log" 2>&1 || { cat "$tmp/distinct.log" >&2; exit 1; }
[ "$(head -c 7 "$tmp/libdistinct.h")" = '!<arch>' ]
[ -s "$tmp/distinct.h" ]
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
printf 'ok %s library output collisions, header failure cleanup and distinct explicit suffix\n' "$backend"
