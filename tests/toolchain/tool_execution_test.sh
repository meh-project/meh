#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: tool_execution_test.sh COMPILER FROZEN_STDLIB [CACHE_DIR]}
stdlib=${2:?frozen standard library with shared capture required}
cache=${3:-}
case "$(uname -s):$(uname -m)" in Darwin:arm64) ;; *) exit 0 ;; esac
temporary_root=${TMPDIR:-"$root/.bench-work"}; mkdir -p "$temporary_root"
work=$(mktemp -d "$temporary_root/meh-tool-execution.XXXXXX")
# The child prints its physical working directory, including /private/tmp.
work=$(CDPATH= cd -- "$work" && pwd -P)
cleanup() {
	status=$?
	if [ "$status" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$work"; else printf 'Tool execution artefacts: %s\n' "$work" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$work/unit"
cp "$root/tests/toolchain/fixtures/tool_execution.meh" "$work/unit/main.meh"
cp "$root/tests/toolchain/fixtures/tool_dependency_inputs.meh" "$work/unit/"
cp "$root/tests/toolchain/fixtures/tool_delegation_inputs.meh" "$work/unit/"
cp "$root/tests/toolchain/fixtures/tool_loader_environment.meh" "$work/unit/"
cp "$root/mehc/build/driver/build_tool_inputs.meh" "$root/mehc/build/cache/build_hash.meh" "$root/mehc/platform/host/tool_execution_common.meh" "$root/mehc/tooling/toolchain/tool_code_identity.meh" "$root/mehc/tooling/toolchain/tool_history_darwin_arm64.meh" "$work/unit/"
cp "$root/mehc/platform/host/build_digest_linux.meh" "$work/unit/digest.meh"
cp "$root/mehc/tooling/toolchain/tool_image_dependencies.meh" "$root/mehc/tooling/toolchain/tool_dependencies_darwin_arm64.meh" \
	"$root/mehc/tooling/toolchain/tool_snapshot_darwin_arm64.meh" "$root/mehc/build/cache/build_cache_record.meh" "$work/unit/"
# Inject replacement only at the launch boundary; the identity reader, mapped
# vnode check, kernel query, cleanup and cache-context decisions are production.
sed -e 's/^fn platformToolCapture(/fn actualPlatformToolCapture(/' \
	-e 's/code = posix_spawn(/code = proofSpawn(/' \
	"$root/mehc/platform/host/tool_execution_darwin_arm64.meh" > "$work/unit/native.meh"
{ printf '@mod mehc\n@inc os\n@inc crypto\n'; sed -n '/^fn executableContentHash(/,/^}/p' "$root/mehc/tooling/toolchain/native_tools.meh"; sed -n '/^fn cacheField(/,/^}/p' "$root/mehc/build/cache/build_cache.meh"; } > "$work/unit/content.meh"
{
	printf '@mod mehc\n@inc os\n@inc io\nfn diagnosticMessage(message:string) { eprintln("{}", message) }\n'
	sed -n '/^fn artifactCacheRoot(/,/^}/p; /^fn writeArtifactFile(/,/^}/p; /^fn writeArtifactTemporary(/,/^}/p' "$root/mehc/build/cache/build_cache.meh"
} > "$work/unit/build_input_read.meh"
native_linker=$(/usr/bin/xcrun --find ld)
sdk=$(/usr/bin/xcrun --sdk macosx --show-sdk-path)
mkdir "$work/reference"
for name in main middle delegate; do
	/usr/bin/as -arch arm64 -mmacosx-version-min=15.0 "$root/tests/toolchain/fixtures/tool_dependencies/$name.s" -o "$work/reference/$name.o"
done
for generation in a b; do
	label=A; [ "$generation" = a ] || label=B
	cat "$root/tests/toolchain/fixtures/tool_dependencies/provider.s" > "$work/reference/provider-$generation.s"
	printf '\n.cstring\nLgeneration:\n.asciz "generation %s"\n' "$label" >> "$work/reference/provider-$generation.s"
	/usr/bin/as -arch arm64 -mmacosx-version-min=15.0 "$work/reference/provider-$generation.s" -o "$work/reference/provider-$generation.o"
done
for backend in ${MEH_TOOL_EXECUTION_BACKENDS:-native llvm}; do
	mkdir -p "$work/$backend/directory with spaces"
	mkdir "$work/$backend/providers-a" "$work/$backend/providers-b" "$work/$backend/middle"
	"$native_linker" -arch arm64 -platform_version macos 15.0 15.0 -syslibroot "$sdk" -lSystem "$work/reference/delegate.o" -o "$work/$backend/delegating tool"
	for generation in a b; do
		"$native_linker" -dylib -arch arm64 -platform_version macos 15.0 15.0 -syslibroot "$sdk" -lSystem -install_name @rpath/libprovider.dylib "$work/reference/provider-$generation.o" -o "$work/$backend/providers-$generation/libprovider.dylib"
	done
	ln -s providers-a "$work/$backend/provider-selection"
	ln -s providers-b "$work/$backend/provider-next"
	for profile in parent loader; do
		local_rpath=; inherited_rpath="@executable_path/provider-selection"
		if [ "$profile" = loader ]; then local_rpath="@loader_path/../provider-selection"; inherited_rpath=; fi
		if [ -n "$local_rpath" ]; then
			"$native_linker" -dylib -arch arm64 -platform_version macos 15.0 15.0 -syslibroot "$sdk" -lSystem -install_name "@rpath/libmiddle-$profile.dylib" -rpath "$local_rpath" "$work/reference/middle.o" "$work/$backend/provider-selection/libprovider.dylib" -o "$work/$backend/middle/libmiddle-$profile.dylib"
		else
			"$native_linker" -dylib -arch arm64 -platform_version macos 15.0 15.0 -syslibroot "$sdk" -lSystem -install_name "@rpath/libmiddle-$profile.dylib" "$work/reference/middle.o" "$work/$backend/provider-selection/libprovider.dylib" -o "$work/$backend/middle/libmiddle-$profile.dylib"
		fi
		if [ -n "$inherited_rpath" ]; then
			"$native_linker" -arch arm64 -platform_version macos 15.0 15.0 -syslibroot "$sdk" -lSystem -rpath @executable_path/middle -rpath "$inherited_rpath" "$work/reference/main.o" "$work/$backend/middle/libmiddle-$profile.dylib" -o "$work/$backend/provider tool $profile"
		else
			"$native_linker" -arch arm64 -platform_version macos 15.0 15.0 -syslibroot "$sdk" -lSystem -rpath @executable_path/middle "$work/reference/main.o" "$work/$backend/middle/libmiddle-$profile.dylib" -o "$work/$backend/provider tool $profile"
		fi
	done
	mkdir -p "$work/$backend/physical/middle"
	ln -s physical/middle "$work/$backend/middle-alias"
	ln -s ../providers-a "$work/$backend/physical/provider-selection"
	"$native_linker" -dylib -arch arm64 -platform_version macos 15.0 15.0 -syslibroot "$sdk" -lSystem -install_name @rpath/libmiddle-symlink.dylib -rpath @loader_path/../provider-selection "$work/reference/middle.o" "$work/$backend/provider-selection/libprovider.dylib" -o "$work/$backend/physical/middle/libmiddle-symlink.dylib"
	"$native_linker" -arch arm64 -platform_version macos 15.0 15.0 -syslibroot "$sdk" -lSystem -rpath @executable_path/middle-alias "$work/reference/main.o" "$work/$backend/physical/middle/libmiddle-symlink.dylib" -o "$work/$backend/provider tool symlink"
	cp /usr/bin/printf "$work/$backend/native tool with spaces"
	cp /usr/bin/true "$work/$backend/replacement"
	/usr/bin/codesign --force --sign - --identifier meh.test.tool.a --timestamp=none "$work/$backend/native tool with spaces" > "$work/$backend/sign-a.log" 2>&1
	/usr/bin/codesign --force --sign - --identifier meh.test.tool.b --timestamp=none "$work/$backend/replacement" > "$work/$backend/sign-b.log" 2>&1
	printf '#!/bin/sh\nprintf "%%s\\n" "$0" "$MEH_ATTEST_ENV" "$PWD"\n' > "$work/$backend/wrapper"
	chmod +x "$work/$backend/wrapper"
	printf payload > "$work/$backend/payload"
	mkfifo "$work/$backend/fifo"
	ruby -e 'File.open(ARGV[0], "wb") { |f| f.truncate(1073741825) }' "$work/$backend/oversized"
done
"$compiler" script --stdlib "${stdlib:-$root/stdlib}" "$root/tests/toolchain/localise_compiler_fixture.meh" "$work/unit"
find "$work/unit" "$stdlib" -type f -exec shasum -a 256 {} + > "$work/frozen.sha256"
find "$work/reference" -type f -exec shasum -a 256 {} + >> "$work/frozen.sha256"
for backend in ${MEH_TOOL_EXECUTION_BACKENDS:-native llvm}; do
	find "$work/$backend/providers-a" "$work/$backend/providers-b" "$work/$backend/middle" "$work/$backend/physical/middle" -type f -exec shasum -a 256 {} + >> "$work/frozen.sha256"
	shasum -a 256 "$work/$backend/provider tool parent" "$work/$backend/provider tool loader" "$work/$backend/provider tool symlink" >> "$work/frozen.sha256"
	shasum -a 256 "$work/$backend/delegating tool" >> "$work/frozen.sha256"
done
shasum -a 256 "$compiler" >> "$work/frozen.sha256"
[ -n "$cache" ] || cache="$work/cache"
limit=$(command -v gtimeout || command -v timeout)
for backend in ${MEH_TOOL_EXECUTION_BACKENDS:-native llvm}; do
	selection=; linker=--linker=mld; if [ "$backend" = llvm ]; then selection=llvm; linker=; fi
	MEH_BACKEND="$selection" MEH_CACHE_DIR="$cache" "$limit" -k 5 90 "$compiler" build "$work/unit" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib $linker --strip never --force -o "$work/check" > "$work/$backend.build.log" 2>&1 || { cat "$work/$backend.build.log" >&2; exit 1; }
	MEH_CACHE_DIR="$work/$backend/tool-cache" MEH_TEST_NATIVE_LINKER="$native_linker" MEH_LEAK=1 "$limit" -k 2 30 "$work/check" "$work/$backend" > "$work/$backend.run.log" 2>&1 || { cat "$work/$backend.run.log" >&2; exit 1; }
	grep -Eq '^ok attested tool generations \([0-9]+ checks\)$' "$work/$backend.run.log"
	grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$work/$backend.run.log"
	cat "$work/$backend.run.log"
	MEH_CACHE_DIR="$work/$backend/tool-cache" "$limit" -k 2 15 "$work/check" "$work/$backend" closed > "$work/$backend-closed.log" 2>&1 || { cat "$work/$backend-closed.log" >&2; exit 1; }
	[ "$(cat "$work/$backend/closed.result")" = passed ]
	rm "$work/check"
done
shasum -a 256 -c "$work/frozen.sha256" > "$work/frozen.verify.log"
