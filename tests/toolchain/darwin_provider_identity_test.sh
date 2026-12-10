#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: darwin_provider_identity_test.sh COMPILER [FROZEN_STDLIB] [CACHE_DIR]}
stdlib=${2:-"$root/stdlib"}
cache=${3:-}
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
temporary_root=${TMPDIR:-"$root/.bench-work"}; mkdir -p "$temporary_root"
tmp=$(mktemp -d "$temporary_root/meh-provider-identity.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Provider identity artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir -p "$tmp/unit" "$tmp/sdk/usr/lib" "$tmp/custom" "$tmp/remote/sub" \
	"$tmp/frameworks/Child.framework/Versions/B" "$tmp/sdk/System/Library/Frameworks/Child.framework"
ln -s "$tmp/remote/sub" "$tmp/sdk/usr/lib/jump"
cp "$root/mehc/platform/link/darwin_provider_identity.meh" "$tmp/unit/identity.meh"
{ printf '@mod mehc\n'; sed -n '/^class DarwinSearchInputs/,/^}/p' "$root/mehc/platform/link/darwin_search_inputs.meh"; } > "$tmp/unit/search_inputs.meh"
cp "$root/mehc/build/driver/build_link_inputs.meh" "$tmp/unit/link_inputs.meh"
cp "$root/mehc/platform/host/build_digest_darwin.meh" "$tmp/unit/digest.meh"
metadata_source=${MEH_PROVIDER_METADATA_SOURCE:-"$root/mehc/build/driver/runtime_provider_metadata.meh"}
{ printf '@mod mehc\n@inc object\n'; sed -n '/^fn runtimeProviderMetadata(/,/^}/p; /^fn runtimeProviderImageMetadata(/,/^}/p' "$metadata_source"; } > "$tmp/unit/provider_metadata.meh"

cp "$root/tests/toolchain/fixtures/darwin_provider_identity_unit.meh" "$tmp/unit/unit.meh"
printf '@mod mehc\n@inc crypto\n@inc os\n@inc macholink\n@inc ar\n' > "$tmp/unit/helpers.meh"
sed -n '/^fn cacheField(/,/^}/p' "$root/mehc/build/cache/build_cache.meh" >> "$tmp/unit/helpers.meh"
printf '@inc io\n@inc strings\n@inc binary\n' >> "$tmp/unit/helpers.meh"
sed -n '/^fn darwinInternalLinkHost(/,/^}/p' "$root/mehc/platform/link/darwin_link_config.meh" >> "$tmp/unit/helpers.meh"
sed -n '/^fn amd64WindowsTarget(/,/^}/p' "$root/mehc/platform/link/windows_amd64_target.meh" >> "$tmp/unit/helpers.meh"
sed -n '/^const buildCacheRecordMaxLimit:/p; /^const buildCache.*Magic:/p; /^fn cacheRecordLine(/,/^}/p; /^fn cacheRecordHex(/,/^}/p; /^fn readExactBuildBytes(/,/^}/p; /^fn readBuildCacheBytes(/,/^}/p; /^fn readMatchingBuildBytes(/,/^}/p' "$root/mehc/build/cache/build_cache_record.meh" >> "$tmp/unit/helpers.meh"
sed -n '/^fn writeArtifactBytes(/,/^}/p; /^fn writeArtifactFile(/,/^}/p; /^fn writeArtifactTemporary(/,/^}/p' "$root/mehc/build/cache/build_cache.meh" >> "$tmp/unit/helpers.meh"
sed -n '/^fn moduleDigest(/,/^}/p' "$root/mehc/build/modules/module_dist.meh" >> "$tmp/unit/helpers.meh"
sed -n '/^fn runSelectedDarwinLink(/,/^}/p' "$root/mehc/platform/link/darwin_internal_link.meh" >> "$tmp/unit/helpers.meh"
sed -n '/^fn staticLibraryDependencyObjects(/,/^}/p' "$root/mehc/build/publication/build_archive.meh" >> "$tmp/unit/helpers.meh"
printf '.file 1 "held-provider.meh"\n.text\n.globl _main\n_main:\n.loc 1 1 0\n bl _held\n ret\n' > "$tmp/owned.s"
/usr/bin/as -arch arm64 -g -mmacosx-version-min=15.0 "$tmp/owned.s" -o "$tmp/owned.o"
touch -t 202001020304.05 "$tmp/owned.o"
/usr/bin/ar -rcs "$tmp/dependency.a" "$tmp/owned.o"
mkdir "$tmp/metadata"
sdk=$(/usr/bin/xcrun --sdk macosx --show-sdk-path)
for generation in before after; do
 printf '.text\n.globl _snapshot_%s\n_snapshot_%s: ret\n' "$generation" "$generation" > "$tmp/metadata/provider.s"
 /usr/bin/as -arch arm64 -mmacosx-version-min=15.0 "$tmp/metadata/provider.s" -o "$tmp/metadata/provider.o"
 /usr/bin/ld -dylib -arch arm64 -platform_version macos 15.0 15.0 -syslibroot "$sdk" -lSystem -install_name @rpath/libmeh_runtime.dylib "$tmp/metadata/provider.o" -o "$tmp/metadata/$generation.dylib"
done
"$compiler" script --stdlib "${stdlib:-$root/stdlib}" "$root/tests/toolchain/localise_compiler_fixture.meh" "$tmp/unit"
find "$tmp/unit" "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" >> "$tmp/frozen.sha256"
[ -n "$cache" ] || cache="$tmp/cache"
unset MEH_LEAK
limit=$(command -v gtimeout || command -v timeout)
if ! MEH_BACKEND= MEH_CACHE_DIR="$cache" "$limit" -k 5 90 "$compiler" build "$tmp/unit" --stdlib "$stdlib" \
	--runtime full --static-runtime --static-stdlib --linker=mld -o "$tmp/test" > "$tmp/build.log" 2>&1; then
	cat "$tmp/build.log" >&2; exit 1
fi
for mode in library framework parent; do
	MEH_LEAK=1 MEH_PROVIDER_IDENTITY_ROOT="$tmp" MEH_PROVIDER_IDENTITY_CASE="$mode" "$limit" -k 2 20 "$tmp/test" > "$tmp/$mode.log" 2>&1 || { cat "$tmp/$mode.log" >&2; exit 1; }
	cat "$tmp/$mode.log"
	grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/$mode.log"
done
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
