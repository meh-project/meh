#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
seed=${1:-${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/build/standalone-v0/mehc}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-platform-targets.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "platform targets: $*" >&2
	exit 1
}

[ -x "$seed" ] || fail "bootstrap compiler not found: $seed"

if ! MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" MEH_CACHE_DIR="$tmp/cache" \
	"$seed" build "$root/mehc" --stdlib "$root/stdlib" -o "$tmp/mehc" --force >"$tmp/build.log" 2>&1
then
	cat "$tmp/build.log" >&2
	fail "could not build self-hosted compiler"
fi

"$root/tests/toolchain/platform_targets_test.sh" "$tmp/mehc"
