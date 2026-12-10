#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: cache_read_failures_test.sh COMPILER FROZEN_STDLIB [CACHE_DIR] [RECEIPT_DIR]}
stdlib=${2:?frozen standard library required}
cache=${3:-}
receipts=${4:-}
test_tmp=${TMPDIR:-"$root/.bench-work"}
mkdir -p "$test_tmp"
tmp=$(mktemp -d "$test_tmp/codex-meh-cache-read.XXXXXX")
cleanup() {
	status=$?
	if [ -n "$receipts" ]; then mkdir -p "$receipts"; for f in "$tmp"/*.log "$tmp"/*.sha256; do [ ! -f "$f" ] || cp "$f" "$receipts/"; done; fi
	if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Cache read artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/unit"
cp "$root/tests/toolchain/fixtures/cache_read_failures/main.meh" "$tmp/unit/main.meh"
cp "$root/mehc/build/cache/build_hash.meh" "$tmp/unit/hash.meh"
cp "$root/mehc/platform/host/build_digest_linux.meh" "$tmp/unit/digest.meh"
sed 's/^fn readBuildCacheRecord(/fn actualReadBuildCacheRecord(/' "$root/mehc/build/cache/build_cache_record.meh" > "$tmp/unit/record.meh"
{
	printf '@mod mehc\n@inc os\n@inc strings\n@inc binary\n@inc crypto\n@inc io\n'
	for name in buildCacheRecordPath writeArtifactBytes writeArtifactFile writeArtifactTemporary cachedOutputMatches restoreCachedOutput restoreGuardedCachedOutput publishCachedOutput cachedArtifactMatchesTarget cacheArtifactByIdentity publishOwnedBuildCache; do
		sed -n "/^fn $name(/,/^}/p" "$root/mehc/build/cache/build_cache.meh" | sed -e 's/= os.Readfile(/= proofReadfile(/' -e 's/targetimage.ArtifactMatchesTarget(/artifactMatchesTarget(/g' -e 's/targetimage.LinkedImageMatchesTarget(/linkedImageMatchesTarget(/g'
	done
	sed -n '/^fn libraryHeaderPath(/,/^}/p; /^fn libraryHeaderConflicts(/,/^}/p' "$root/mehc/build/publication/build_output_paths.meh"
	sed -n '/^fn stemName(/,/^}/p; /^fn canonicalPath(/,/^}/p; /^fn isAppleHost(/,/^}/p; /^fn isAppleTarget(/,/^}/p' "$root/mehc/build/driver/build_tools.meh"
	sed -n '/^fn windowsImportLibraryPath(/,/^}/p' "$root/mehc/platform/link/windows_amd64_target.meh"
	printf 'fn RecordingBuild() bool { ret false }\nfn RecordDecision(_:string, _:string, _:string, _:string) {}\n'
	sed -n '/^fn executableContentHash(/,/^}/p' "$root/mehc/tooling/toolchain/native_tools.meh" | sed 's/= os.Open(/= proofOpen(/'
} > "$tmp/unit/actual.meh"
sed -e 's/^@mod compiler$/@mod mehc/' -e 's/os.Readfile(/proofReadfile(/' "$root/mehc/compiler/source_inputs.meh" > "$tmp/unit/inputs.meh"
{ printf '@mod mehc\n@inc crypto\n'; sed -n '/^fn cacheCapturedKey(/,/^}/p; /^fn cacheCapturedInputFields(/,/^}/p' "$root/mehc/build/cache/build_cache_inputs.meh"; } > "$tmp/unit/key.meh"
sh "$root/tests/toolchain/cache_publication_fixture.sh" "$root" "$tmp/unit" ordinary
"$compiler" script --stdlib "${stdlib:-$root/stdlib}" "$root/tests/toolchain/localise_compiler_fixture.meh" "$tmp/unit"
find "$tmp/unit" "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/source.sha256"
shasum -a 256 "$compiler" >> "$tmp/source.sha256"
[ -n "$cache" ] || cache="$tmp/cache"
limit=$(command -v gtimeout || command -v timeout)
unset MEH_LEAK
for backend in ${MEH_CACHE_READ_BACKENDS:-native}; do
	MEH_CACHE_DIR="$cache" "$limit" -k 5 90 "$compiler" build "$tmp/unit" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --linker=mld -o "$tmp/check" > "$tmp/$backend.build.log" 2>&1 || { cat "$tmp/$backend.build.log" >&2; exit 1; }
	mkdir "$tmp/files-$backend"
	MEH_LEAK=1 "$limit" -k 2 90 "$tmp/check" "$tmp/files-$backend" > "$tmp/$backend.run.log" 2>&1 || { cat "$tmp/$backend.run.log" >&2; exit 1; }
	cat "$tmp/$backend.run.log"
	grep -Fxq 'ok cache read failures (50 checks)' "$tmp/$backend.run.log"
	grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/$backend.run.log"
	rm "$tmp/check"
done
shasum -a 256 -c "$tmp/source.sha256" > "$tmp/frozen.verify.log"
