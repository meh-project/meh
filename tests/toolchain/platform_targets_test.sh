#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:-${MEH_COMPILER:-$root/mehc/mehc}}
mode=${2:-all}
case "$mode" in
	all|native) ;;
	*) echo 'usage: platform_targets_test.sh [COMPILER] [all|native]' >&2; exit 2 ;;
esac
tmpd=$(mktemp -d)
trap 'rm -rf "$tmpd"' EXIT

case "$(uname -sm)" in
	'Darwin arm64')
		timeout=$(command -v gtimeout || command -v timeout || true)
		[ -n "$timeout" ] || { echo 'platform targets: timeout is required' >&2; exit 1; }
		printf 'darwin\narm64\n' > "$tmpd/expected"
		for backend in direct llvm; do
			selected=
			[ "$backend" != llvm ] || selected=llvm
			if ! MEH_BACKEND="$selected" MEH_CACHE_DIR="$tmpd/cache-$backend" \
				"$timeout" -k 5 90 "$compiler" build "$root/tests/toolchain/build_target_constants.meh" \
				--stdlib "$root/stdlib" --static-runtime --static-stdlib --force \
				-o "$tmpd/identity-$backend" > "$tmpd/identity-$backend.log" 2>&1; then
				cat "$tmpd/identity-$backend.log" >&2; exit 1
			fi
			"$timeout" -k 2 10 "$tmpd/identity-$backend" > "$tmpd/identity-$backend.stdout" 2> "$tmpd/identity-$backend.stderr"
			cmp "$tmpd/expected" "$tmpd/identity-$backend.stdout"
			[ ! -s "$tmpd/identity-$backend.stderr" ]
			if ! MEH_BACKEND="$selected" MEH_CACHE_DIR="$tmpd/cache-$backend" \
				"$timeout" -k 5 90 "$compiler" test "$root/tests/toolchain/platformpkg.meh" \
				--stdlib "$root/stdlib" --static-runtime --static-stdlib --force \
				> "$tmpd/platform-$backend.log" 2>&1; then
				cat "$tmpd/platform-$backend.log" >&2; exit 1
			fi
			grep -q '^ok testPlatformDirectories' "$tmpd/platform-$backend.log"
			printf 'platform native identity and directory resolution ok: %s\n' "$backend"
		done
		;;
	*) echo 'platform native checks: omitted (requires Darwin/arm64)' ;;
esac
[ "$mode" != native ] || exit 0

for target in freebsd/x86_64 freebsd/arm64 openbsd/x86_64 openbsd/arm64 netbsd/x86_64 netbsd/arm64; do
	"$compiler" emit-ir --runtime full --target "$target" "$root/tests/toolchain/platformpkg.meh" --stdlib "$root/stdlib" -o "$tmpd/target.ll" --force
	llc -filetype=obj "$tmpd/target.ll" -o "$tmpd/target.o"
	echo "platform alias compile ok: $target"
done

for target in x86_64-unknown-linux-gnu aarch64-unknown-linux-gnu x86_64-unknown-freebsd aarch64-unknown-freebsd x86_64-unknown-netbsd aarch64-unknown-netbsd x86_64-unknown-openbsd aarch64-unknown-openbsd x86_64-apple-darwin aarch64-apple-darwin; do
	"$compiler" emit-ir --runtime full --target "$target" "$root/tests/toolchain/platformpkg.meh" --stdlib "$root/stdlib" -o "$tmpd/target.ll" --force
	llc -filetype=obj "$tmpd/target.ll" -o "$tmpd/target.o"
	echo "platform compile ok: $target"
done

# wasm64 identity is recognised, but only wasm32 has a runtime implementation.
for arch in wasm32; do
	"$compiler" emit-ir --runtime full --target "wasi/$arch" "$root/tests/toolchain/build_target_constants.meh" --stdlib "$root/stdlib" -o "$tmpd/identity.ll" --force
	rg -Fq 'c"wasi\00"' "$tmpd/identity.ll"
	rg -Fq "c\"$arch\\00\"" "$tmpd/identity.ll"
	"$compiler" emit-ir --runtime full --target "wasi/$arch" "$root/tests/toolchain/platform_wasi.meh" --stdlib "$root/stdlib" -o "$tmpd/wasi.ll" --force
	rg -Fq 'unsupported on WASI' "$tmpd/wasi.ll"
	if rg -Fq 'HOME must' "$tmpd/wasi.ll"; then
		echo "WASI incorrectly selected native directory resolution" >&2
		exit 1
	fi
	llc -filetype=obj "$tmpd/wasi.ll" -o "$tmpd/wasi.o"
	echo "platform compile and identity ok: wasi/$arch"
done
