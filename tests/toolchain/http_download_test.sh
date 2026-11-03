#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "$0")/../.." && pwd)"
compiler="${1:-$root/mehc/mehc}"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/meh-http-download.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "http_download_test: $*" >&2
	exit 1
}

[ -x "$compiler" ] || fail "self-hosted compiler not found: $compiler"

"$compiler" tool list > "$tmp/tool-list"
grep -q '^toolchain.aarch64-linux-musl' "$tmp/tool-list" || fail "compiler has no tool-install driver"

MEH_CACHE_DIR="$tmp/test-cache" \
	sh "$root/tests/tools/tool_test.sh" "$compiler"

proxy_port=$((26000 + $$ % 10000))
proxy_url="http://user:pass@127.0.0.1:$proxy_port"
proxy_seen="$tmp/proxy-used"
HTTP_PROXY="$proxy_url" http_proxy= HTTPS_PROXY= https_proxy= ALL_PROXY= all_proxy= \
	NO_PROXY= no_proxy= MEH_TEST_PROXY_PORT="$proxy_port" \
	MEH_TEST_PROXY_SEEN="$proxy_seen" MEH_TEST_PROXY_MODE=required \
	MEH_CACHE_DIR="$tmp/proxy-cache" \
	sh "$root/tests/tools/tool_test.sh" "$compiler"

rm -f "$proxy_seen"
HTTP_PROXY="$proxy_url" http_proxy= HTTPS_PROXY= https_proxy= ALL_PROXY= all_proxy= \
	NO_PROXY=127.0.0.1 no_proxy=127.0.0.1 MEH_TEST_PROXY_PORT="$proxy_port" \
	MEH_TEST_PROXY_SEEN="$proxy_seen" MEH_TEST_PROXY_MODE=excluded \
	MEH_CACHE_DIR="$tmp/no-proxy-cache" \
	sh "$root/tests/tools/tool_test.sh" "$compiler"

echo "self-hosted HTTP download: ok"
