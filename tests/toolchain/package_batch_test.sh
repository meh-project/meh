#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: package_batch_test.sh COMPILER FROZEN_STDLIB [CACHE_DIR] [RECEIPT_DIR]}
stdlib=${2:?frozen standard library required}
cache=${3:-}
receipts=${4:-}
temporary_root=${TMPDIR:-"$root/.bench-work"}
mkdir -p "$temporary_root"
tmp=$(mktemp -d "$temporary_root/meh-package-batch.XXXXXX")
cleanup() {
	status=$?
	if [ -n "$receipts" ]; then
		mkdir -p "$receipts"
		for file in "$tmp"/*.log "$tmp"/*.sha256; do [ ! -f "$file" ] || cp "$file" "$receipts/"; done
	fi
	if [ "$status" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$tmp"; else printf 'Package batch artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/unit" "$tmp/stages"
cp "$root/tests/toolchain/fixtures/package_batch/"*.meh "$tmp/unit/"
for source in build/driver/build_tool_inputs build/cache/build_hash platform/host/tool_execution_common tooling/toolchain/tool_code_identity; do
	sed 's/@mod mehc/@mod packageproof/' "$root/mehc/$source.meh" > "$tmp/unit/${source##*/}.meh"
done
platform=$(uname -s | tr '[:upper:]' '[:lower:]')
sed 's/@mod mehc/@mod packageproof/' "$root/mehc/platform/host/build_digest_$platform.meh" > "$tmp/unit/digest.meh"
case "$(uname -s):$(uname -m)" in
	Darwin:arm64)
		{
			printf '@mod packageproof\nextern fn csops(pid:int32, operation:uint32, output:uint64, size:uint64) int32\nextern fn proc_pidinfo(pid:int32, flavor:int32, address:uint64, output:uint64, size:int32) int32\nextern fn open(path:uint64, flags:int32) int32\n'
			sed 's/@mod mehc/@mod packageproof/' "$root/mehc/platform/host/tool_execution_darwin_arm64.meh"
		} > "$tmp/unit/tool_native.meh"
		sed 's/@mod mehc/@mod packageproof/' "$root/mehc/tooling/toolchain/tool_history_darwin_arm64.meh" > "$tmp/unit/tool_history.meh"
		for source in tool_image_dependencies tool_dependencies_darwin_arm64 tool_snapshot_darwin_arm64; do
			sed 's/@mod mehc/@mod packageproof/' "$root/mehc/tooling/toolchain/$source.meh" > "$tmp/unit/$source.meh"
		done ;;
	*) sed 's/@mod mehc/@mod packageproof/' "$root/mehc/platform/host/tool_execution_linux.meh" > "$tmp/unit/tool_native.meh" ;;
esac
# All archive/staging/identity bodies are production code. Configuration seams
# describe a content-only declarative project; injected failures affect only
# selected process/publication boundaries, never archive construction.
sed -e 's/@mod mehc/@mod packageproof/' -e '/^@inc compiler$/d' \
	-e 's/^fn runPackageArchive(/fn actualRunPackageArchive(/' \
	-e 's/err = runPackageArchive(/err = proofArchive(/' \
	-e 's/publicationError = os.Rename(/publicationError = proofPublishRename(/' \
	"$root/mehc/build/publication/build_package.meh" > "$tmp/unit/prepared.meh"
{
	printf '@mod packageproof\n@inc os\n@inc strings\n@inc json\n@inc binary\n@inc io\n@inc crypto\n'
	sed -n '/^fn buildCacheCompilerIdentity(/,/^}/p' "$root/mehc/platform/host/build_execution_common.meh"
	sed -n '/^const mehPathSlash:/p; /^const mehPathColon:/p' "$root/mehc/build/driver/build_spec.meh"
	for name in installPkg stageDeclarativeProjects copyDir copyFile projectBase baseName isLibArtifact installPath moduleBase safeInstallDestination packageTar canonicalPackageFormat isCompilerProject packageCachePath packageCacheHit writePackageCache copyCompilerStdlib; do
		if [ "$name" = copyFile ]; then
			sed -n '/^fn copyFile(/,/^}/p' "$root/mehc/build/publication/build_install.meh" | sed -e 's/os.Readfile(/proofCopyReadfile(/g' -e 's/os.Mkdirall(/proofCopyMkdirall(/g' -e 's/os.StatInfo(/proofCopyStatInfo(/g' -e 's/os.Chmod(/proofCopyChmod(/g' -e 's/os.Rename(/proofCopyRename(/g' -e 's/nano()/int64(1)/g'
		else
			sed -n "/^fn $name(/,/^}/p" "$root/mehc/build/publication/build_install.meh"
		fi
	done
	sed -n '/^fn graphTargets(/,/^}/p; /^class TargetSpec$/,/^}/p' "$root/mehc/build/driver/build_mehk.meh"
	sed -n '/^fn trimTrailingSlash(/,/^}/p' "$root/mehc/build/driver/build_spec.meh"
	sed -n '/^fn cacheField(/,/^}/p; /^fn artifactCacheRoot(/,/^}/p; /^fn writeArtifactBytes(/,/^}/p; /^fn writeArtifactFile(/,/^}/p; /^fn writeArtifactTemporary(/,/^}/p; /^fn splitColon(/,/^}/p' "$root/mehc/build/cache/build_cache.meh" | sed 's/os.CreateTemp(/proofCopyCreateTemp(/g'
	sed -n '/^fn moduleDigest(/,/^}/p' "$root/mehc/build/modules/module_dist.meh"
	sed -n '/^fn removeTree(/,/^fn cmdTool(/p' "$root/mehc/build/driver/build_commands.meh" | sed '$d'
	sed -n '/^fn stageInstallPaths(/,/^}/p; /^fn windowsInstallVolume(/,/^}/p' "$root/mehc/build/publication/build_install_transaction.meh"
	sed -n '/^fn amd64WindowsTarget(/,/^}/p; /^fn windowsImportLibraryPath(/,/^}/p' "$root/mehc/platform/link/windows_amd64_target.meh"
	sed -n '/^fn libraryHeaderPath(/,/^}/p' "$root/mehc/build/publication/build_output_paths.meh"
	for name in findPathTool dirOf isAppleHost isAppleTarget targetOsName stemName libraryNameFromOutput compilerHostPathList compilerToolSearchPath; do
		sed -n "/^fn $name(/,/^}/p" "$root/mehc/build/driver/build_tools.meh"
	done
	sed -n '/^fn SortStrings(/,/^}/p' "$root/mehc/compiler/a_types.meh"
	sed -n '/^fn executableContentHash(/,/^}/p' "$root/mehc/tooling/toolchain/native_tools.meh"
} > "$tmp/unit/actual.meh"
sed -e 's/@mod mehc/@mod packageproof/' -e 's/renameError = os.Rename(/renameError = proofRecordRename(/' "$root/mehc/build/cache/build_cache_record.meh" > "$tmp/unit/record.meh"
[ -n "$cache" ] || cache="$tmp/cache"
limit=$(command -v gtimeout || command -v timeout || true)
[ -n "$limit" ] || { echo 'timeout command required' >&2; exit 1; }
"$compiler" script --stdlib "${stdlib:-$root/stdlib}" "$root/tests/toolchain/localise_compiler_fixture.meh" "$tmp/unit"
find "$tmp/unit" "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/source.sha256"
shasum -a 256 "$compiler" >> "$tmp/source.sha256"
unset MEH_LEAK
for backend in ${MEH_PACKAGE_BATCH_BACKENDS:-native llvm}; do
	selection=; linker=--linker=mld
	if [ "$backend" = llvm ]; then selection=llvm; linker=; fi
	if ! MEH_BACKEND="$selection" MEH_CACHE_DIR="$cache" "$limit" -k 5 90 "$compiler" build "$tmp/unit" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --strip never $linker -o "$tmp/check" > "$tmp/$backend.build.log" 2>&1; then
		cat "$tmp/$backend.build.log" >&2; exit 1
	fi
	mkdir "$tmp/files-$backend"
	if ! TMPDIR="$tmp/stages" MEH_CACHE_DIR="$tmp/files-$backend/cache" MEH_LEAK=1 "$limit" -k 2 30 "$tmp/check" "$tmp/files-$backend" > "$tmp/$backend.run.log" 2>&1; then cat "$tmp/$backend.run.log" >&2; exit 1; fi
	cat "$tmp/$backend.run.log"
	checks=182
	case "$(uname -s):$(uname -m)" in Darwin:arm64) checks=185 ;; esac
	grep -Fxq "ok package batch ($checks checks)" "$tmp/$backend.run.log"
	grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/$backend.run.log"
	[ -z "$(ls -A "$tmp/stages")" ] || { echo 'private package stage leaked' >&2; exit 1; }
	rm "$tmp/check"
done
shasum -a 256 -c "$tmp/source.sha256" > "$tmp/frozen.verify.log"
