#!/bin/bash
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
compiler=${1:?compiler required}; stdlib=${2:?frozen standard library required}
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
temporary_root=${TMPDIR:-"$root/.bench-work"}; mkdir -p "$temporary_root"
tmp=$(mktemp -d "$temporary_root/meh-executing-identity.XXXXXX")
cleanup() {
	result=$?
	if [ "$result" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$tmp";
	else printf 'Executing identity artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
mkdir -p "$tmp/unit/asm"
cp "$root/tests/toolchain/fixtures/executing_compiler_identity/main.meh" "$tmp/unit/"
# This fixture exercises mapped-image identity and publication. The development
# epoch key separately depends on the compiler backend and ABI configuration.
sed '/^fn compilerCompatibilityKey()/,/^fn executingCompilerRename(/{ /^fn executingCompilerRename(/!d; }' \
	"$root/mehc/build_execution_common.meh" > "$tmp/unit/build_execution_common.meh"
cp "$root/mehc/build_execution_darwin_arm64.meh" "$root/mehc/build_hash.meh" "$root/mehc/compiler_cache_lock.meh" "$tmp/unit/"
sed -n '/^extern fn flock(/p' "$root/mehc/arm64_runtime_library.meh" >> "$tmp/unit/compiler_cache_lock.meh"
cp "$root/mehc/build_digest_linux.meh" "$tmp/unit/digest.meh"
cp "$root/mehc/asm/execution_darwin_arm64.s" "$tmp/unit/asm/"
sdk=$(/usr/bin/xcrun --sdk macosx --show-sdk-path)
for value in 11 22; do
	printf '.text\n.globl _ProviderValue\n_ProviderValue: mov x0, #%s\n ret\n' "$value" > "$tmp/provider-$value.s"
	/usr/bin/as -arch arm64 -mmacosx-version-min=15.0 "$tmp/provider-$value.s" -o "$tmp/provider-$value.o"
	/usr/bin/ld -dylib -arch arm64 -platform_version macos 15.0 15.0 -syslibroot "$sdk" -lSystem "$tmp/provider-$value.o" -o "$tmp/provider-$value.dylib"
done
ruby "$root/tests/toolchain/localise_compiler_fixture.rb" "$tmp/unit"
find "$tmp/unit" "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" "$0" "$tmp/provider-11.dylib" "$tmp/provider-22.dylib" >> "$tmp/frozen.sha256"
limit=$(command -v gtimeout || command -v timeout)
for backend in ${MEH_EXECUTION_BACKENDS:-native llvm}; do
	selection=; linker=mld
	if [ "$backend" = llvm ]; then selection=llvm; linker=/usr/bin/ld; fi
	MEH_BACKEND="$selection" MEH_CACHE_DIR="$tmp/cache" "$limit" -k 5 120 "$compiler" build "$tmp/unit" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --linker "$linker" -o "$tmp/subject-$backend" > "$tmp/$backend.build.log" 2>&1 || { cat "$tmp/$backend.build.log"; exit 1; }
	for mode in stable repeat provider-a provider-b replace-main replace-after unlink-after replace-before unlink-before load aba; do
		case_dir="$tmp/$backend-$mode"; mkdir "$case_dir"
		cp "$tmp/subject-$backend" "$case_dir/running"
		cp "$tmp/provider-11.dylib" "$case_dir/active.dylib"
		cp "$tmp/provider-22.dylib" "$case_dir/replacement"
		selected="$case_dir/active.dylib"; replacement="$case_dir/replacement"; inject=; action=$mode
		case "$mode" in
			repeat) action=stable ;;
			provider-a) action=stable; inject="$case_dir/active.dylib" ;;
			provider-b) action=stable; cp "$tmp/provider-22.dylib" "$case_dir/active.dylib"; inject="$case_dir/active.dylib" ;;
			replace-main) selected="$case_dir/running"; cp /usr/bin/true "$replacement" ;;
			replace-after|unlink-after|replace-before|unlink-before) inject="$case_dir/active.dylib" ;;
		esac
		DYLD_INSERT_LIBRARIES="$inject" MEH_LEAK=1 "$limit" -k 2 15 "$case_dir/running" "$action" "$case_dir" "$selected" "$replacement" > "$tmp/$backend-$mode.log" 2>&1 || { cat "$tmp/$backend-$mode.log"; exit 1; }
		grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/$backend-$mode.log"
	done
	identity() { sed -n 's/^identity=//p' "$tmp/$backend-$1.log"; }
	test "$(identity stable)" = "$(identity repeat)"
	test "$(identity stable)" = "$(identity replace-main)"
	test "$(identity stable)" != "$(identity provider-a)"
	test "$(identity provider-a)" != "$(identity provider-b)"
	test "$(identity provider-a)" = "$(identity replace-after)"
	test "$(identity provider-a)" = "$(identity unlink-after)"
	printf 'Executing identity: %s passed 11 mapped-generation controls; zero leaks\n' "$backend"
done
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
