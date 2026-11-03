#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
bootstrap=${MEH_STAGE1:-${1:-${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/mehc}}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-selfhost-bootstrap.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "selfhost_bootstrap_test: $*" >&2
	exit 1
}

[ -x "$bootstrap" ] || fail "bootstrap compiler not found: $bootstrap"
. "$root/scripts/bootstrap-lib.sh"
seed_args=$(meh_compiler_build_args "$bootstrap")
[ ! -e "$root/mehc/mehscript.c" ] || fail "private mehscript wrapper is in the compiler source directory"

llvm=$(sh "$root/scripts/llvm-tool.sh" opt)
revision=$(git -C "$root" rev-parse HEAD)
bootstrap_version=$("$bootstrap" --version 2>/dev/null || "$bootstrap" version)
llvm_version=$("$llvm" --version | sed -n '1p')
printf 'source revision: %s\nbootstrap: %s\nbootstrap version: %s\nllvm: %s\n' \
	"$revision" "$bootstrap" "$bootstrap_version" "$llvm_version"

MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
	MEH_CACHE_DIR="$tmp/cache" "$bootstrap" build $seed_args "$root/mehc" \
		--stdlib "$root/stdlib" -o "$tmp/mehc" --force >"$tmp/build.log" 2>&1 || {
	cat "$tmp/build.log" >&2
	fail "bootstrap compiler could not build mehc"
}
if grep -q 'mehscript\.c' "$tmp/build.log"; then
	cat "$tmp/build.log" >&2
	fail "normal self-host build compiled the private mehscript wrapper"
fi
version=$(env -u MEH_RUNTIME -u MEH_RUNTIME_LIB "$tmp/mehc" --version) \
	|| fail "self-hosted compiler could not execute"
printf 'self-hosted compiler: %s\nself-hosted version: %s\n' "$tmp/mehc" "$version"

echo "selfhost_bootstrap_test: ok"
