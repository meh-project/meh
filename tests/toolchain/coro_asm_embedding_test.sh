#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
. "$root/scripts/bench-lib.sh"
bench_require_root "$root"
compiler=${1:-"${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/build/standalone-v0/mehc"}
tmpd=$(mktemp -d)
trap 'rm -rf "$tmpd"' EXIT

. "$root/tests/object/inspector.sh"
build_object_inspector "$root" "$tmpd" "$compiler"

MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
	MEH_CACHE_DIR="$tmpd/cache" "$compiler" build \
	"$MEH_BENCH_ROOT/coro/meh/spawnburst.meh" \
	--stdlib "$root/stdlib" -o "$tmpd/coro" --force --debug-info >/dev/null

case "$(uname -s):$(uname -m)" in
	Darwin:arm64) symbol='_meh_ctx_switch'; restore='_meh_ctx_restore'; morestack='_meh_morestack'; syscall='_meh_syscall6' ;;
	Darwin:x86_64) symbol='_meh_ctx_switch'; restore='_meh_ctx_restore'; morestack='_meh_morestack'; syscall='_meh_syscall6' ;;
	Linux:aarch64) symbol='meh_ctx_switch'; restore='meh_ctx_restore'; morestack='meh_morestack'; syscall='meh_syscall6' ;;
	Linux:x86_64) symbol='meh_ctx_switch'; restore='meh_ctx_restore'; morestack='meh_morestack'; syscall='meh_syscall6' ;;
	*) echo "coro assembly embedding: unsupported host" >&2; exit 1 ;;
esac

object_symbols=$("$object_inspector" "$tmpd/coro") || exit 1
if ! printf '%s\n' "$object_symbols" | grep -q " $symbol$"; then
	echo "coro assembly embedding: missing $symbol" >&2
	exit 1
fi
object_symbols=$("$object_inspector" "$tmpd/coro") || exit 1
if ! printf '%s\n' "$object_symbols" | grep -q " $restore$"; then
	echo "coro assembly embedding: missing $restore" >&2
	exit 1
fi
object_symbols=$("$object_inspector" "$tmpd/coro") || exit 1
if ! printf '%s\n' "$object_symbols" | grep -q " $morestack$"; then
	echo "coro assembly embedding: missing $morestack" >&2
	exit 1
fi
object_symbols=$("$object_inspector" "$tmpd/coro") || exit 1
if ! printf '%s\n' "$object_symbols" | grep -q " $syscall$"; then
	echo "coro assembly embedding: missing $syscall" >&2
	exit 1
fi

echo "coro assembly embedding: $symbol, $morestack and $syscall linked"
