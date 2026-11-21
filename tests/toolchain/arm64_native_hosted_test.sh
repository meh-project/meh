#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: arm64_native_hosted_test.sh COMPILER TARGET SYSROOT [RUNNER]}
target=${2:?target triple required}
sysroot=${3:?target sysroot required}
runner=${4:-}
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-arm64-hosted.XXXXXX")
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$work"; else printf 'ARM64 hosted test artefacts: %s\n' "$work" >&2; fi
}
trap cleanup EXIT
cc=$(sh "$root/scripts/llvm-tool.sh" clang "${ARM64_HOSTED_CC:-}" "$target")
linker=$(sh "$root/scripts/llvm-tool.sh" ld.lld "${ARM64_HOSTED_LD:-}" "$target")
mkdir -p "$work/deny/bin"
cat > "$work/deny/bin/blocked" <<'SH'
#!/bin/sh
printf '%s\n' "$0" >> "$MEH_DENIED_TOOL_LOG"
exit 97
SH
chmod +x "$work/deny/bin/blocked"
for name in opt llc llvm-as llvm-link llvm-extract llvm-ar; do ln -s blocked "$work/deny/bin/$name"; done
unset MEH_BACKEND
export MEH_LLVM_PREFIX="$work/deny"
export MEH_DENIED_TOOL_LOG="$work/denied.log" MEH_CACHE_DIR="$work/cache"
set -- --static-runtime --static-stdlib
case "$target" in *-linux-*) set -- "$@" --static ;; esac
build_programme() {
	"$compiler" build "$root/tests/toolchain/fixtures/arm64_elf_hosted/main.meh" --stdlib "$root/stdlib" \
		--target "$target" --runtime full --cc "$cc" --linker "$linker" --sysroot "$sysroot" --strip never -o "$work/programme" "$@"
}
build_programme "$@"
if ! build_programme --force "$@" > "$work/warm.log" 2>&1 ||
	! grep -F 'libmeh_runtime.a: up to date (cached)' "$work/warm.log"; then
	printf 'Native ARM64 hosted build failed to reuse the runtime archive\n' >&2
	cat "$work/warm.log" >&2
	exit 1
fi
run_programme() {
	status=0
	expected=${3:-42}
	if [ -n "$runner" ]; then "$runner" "$1" > "$work/stdout" || status=$?
	else "$1" > "$work/stdout" || status=$?
	fi
	if [ "$status" != "$expected" ] || ! grep -Fxq "$2" "$work/stdout"; then
		printf 'ARM64 hosted programme %s returned %s (expected %s and %s)\n' "$1" "$status" "$expected" "$2" >&2
		cat "$work/stdout" >&2
		exit 1
	fi
}
run_programme "$work/programme" '17-native'
printf 'Native ARM64 hosted startup, owned strings, C stack arguments, coroutine completion and archive reuse passed\n'
"$compiler" build "$root/tests/toolchain/fixtures/darwin_arm64_debug_info/main.meh" --stdlib "$root/stdlib" \
	--target "$target" --runtime full --cc "$cc" --linker "$linker" --sysroot "$sysroot" --debug-info --emit-asm --strip never \
	-o "$work/debug" "$@"
run_programme "$work/debug" 7 0
grep -Fq '.section ".debug_line", "", %progbits' "$work/debug.s"
grep -Fq '.section ".eh_frame", "a", %progbits' "$work/debug.s"
printf 'Native ARM64 ELF hosted debug image and assembly sidecar passed\n'
case "$target" in
	*-linux-*)
		build_programme --workers 4 --force "$@"
		run_programme "$work/programme" '17-native'
		for lifetime in coroutine_defer_lifetimes coroutine_multi_return_lifetimes coroutine_constructor_lifetimes coroutine_capture_lifetimes coroutine_identity_lifetimes coroutine_string_operand_lifetimes coroutine_any_map_read_lifetimes coroutine_map_read_lifetimes coroutine_nested_read_lifetimes coroutine_format_lifetimes coroutine_template_lifetimes coroutine_scalar_union_lifetimes coroutine_syntax_list_lifetimes coroutine_affine_buffer_lifetimes coroutine_callable_list_lifetimes coroutine_global_lifetimes coroutine_byte_string_lifetimes coroutine_record_list_lifetimes coroutine_buffer_field_lifetimes coroutine_string_range_lifetimes coroutine_computed_mutation coroutine_literal_record_lifetimes coroutine_field_conversion_lifetimes coroutine_append_lifetimes coroutine_weak_field_lifetimes coroutine_list_slice_lifetimes coroutine_record_owner_store coroutine_nested_owner_lifetimes coroutine_discard_lifetimes coroutine_map_presence_lifetimes; do
			"$compiler" build "$root/tests/toolchain/fixtures/$lifetime/main.meh" --stdlib "$root/stdlib" \
				--target "$target" --runtime full --cc "$cc" --linker "$linker" --sysroot "$sysroot" --strip never \
				--workers 4 -o "$work/$lifetime" "$@"
			run_programme "$work/$lifetime" 'workers 4' 0
			if [ "$lifetime" = coroutine_format_lifetimes ]; then grep -Fxq '41 -> 7 #17' "$work/stdout"; fi
		done
		printf 'Native Linux ARM64 hosted execution passed with four scheduler workers\n'
		;;
esac

archive="$root/tests/toolchain/fixtures/arm64_elf_archive"
mkdir "$work/archive-src"
cp "$archive/exports.meh" "$work/archive-src/"
build_archive() {
	"$compiler" build "$work/archive-src/exports.meh" --stdlib "$root/stdlib" \
		--target "$target" --runtime none --cc "$cc" --sysroot "$sysroot" -o "$work/libexample.a"
}
build_archive
rm "$work/libexample.a" "$work/example.h"
build_archive > "$work/archive-warm.log" 2>&1
grep -F 'libexample.a: up to date (cached)' "$work/archive-warm.log"
set --
case "$target" in *-linux-*) set -- -static ;; esac
"$cc" --target="$target" --sysroot="$sysroot" --ld-path="$linker" -Wall -Wextra -Werror \
	-I "$work" "$archive/caller.c" "$work/libexample.a" -o "$work/caller" "$@"
run_programme "$work/caller" 'ARM64 ELF C archive OK'
mkdir "$work/rejected"
reject_archive() {
	if "$compiler" build "$work/rejected/exports.meh" --stdlib "$root/stdlib" \
		--target "$target" --runtime none --cc "$cc" --sysroot "$sysroot" -o "$work/rejected/libexample.a" > "$work/rejected.log" 2>&1; then
		printf 'Native ARM64 ELF unexpectedly accepted %s\n' "$1" >&2
		exit 1
	fi
	grep -F "$2" "$work/rejected.log"
	test ! -e "$work/rejected/libexample.a"
}
printf '%s\n' 'fn Message() string { ret "requires an owned result ABI" }' > "$work/rejected/exports.meh"
reject_archive 'an unsupported C export' "native ARM64 ELF library export 'Message' requires"
printf '%s\n' 'fn Count(value:int64) int64 { ret len("prefix " + value.str()) }' > "$work/rejected/exports.meh"
reject_archive 'an archive with an unresolved runtime dependency' 'native ARM64 ELF static library requires the Meh runtime'
test ! -s "$MEH_DENIED_TOOL_LOG"
printf 'Native ARM64 ELF static library, generated C header and C calls passed\n'
