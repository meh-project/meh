#!/bin/sh
# Exercises `meh tool` against a local HTTP server so no external network is
# needed: install/status/list/cache, sha256 verification (good and bad), and
# remove. Uses a fake toolchain tarball served over plain HTTP.
set -eu

MEH="$1"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/meh-tool-test.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
"$ROOT/tests/meh-test/build.sh" "$MEH" "$WORK/meh-test"

# The self-hosted compiler must use its internal HTTP client. Put a failing
# curl first in PATH so a regression cannot silently fall back to it.
mkdir "$WORK/no-curl"
printf '#!/bin/sh\necho "unexpected curl invocation" >&2\nexit 99\n' > "$WORK/no-curl/curl"
chmod +x "$WORK/no-curl/curl"
PATH="$WORK/no-curl:$PATH"
export PATH

PLUGIN_DIR="$WORK/plugins"
export MEH_PLUGIN_DIR="$PLUGIN_DIR"

# A fake toolchain: the layout a musl-cross tarball has after --strip-components.
mkdir -p "$WORK/www/aarch64-linux-musl/sysroot/lib" "$WORK/www/bin"
: > "$WORK/www/aarch64-linux-musl/sysroot/lib/libc.a"
printf '#!/bin/sh\nexit 0\n' > "$WORK/www/bin/aarch64-linux-musl-strip"
chmod +x "$WORK/www/bin/aarch64-linux-musl-strip"
mkdir -p "$WORK/www/include/c++/12.1.0"
: > "$WORK/www/include/c++/12.1.0/algorithm"
(cd "$WORK/www" && tar -czf "$WORK/fake.tgz" . && cp "$WORK/fake.tgz" "$WORK/www/fake.tgz")

if command -v shasum >/dev/null 2>&1; then SHA="$(shasum -a 256 "$WORK/www/fake.tgz" | awk '{print $1}')"
else SHA="$(sha256sum "$WORK/www/fake.tgz" | awk '{print $1}')"
fi

PORT=$((20000 + $$ % 20000))
"$WORK/meh-test" static-server "$WORK/www" "$PORT" >/dev/null 2>&1 &
SERVER_PID=$!
PROXY_PID=""
if [ -n "${MEH_TEST_PROXY_PORT:-}" ]; then
	[ -n "${MEH_TEST_PROXY_SEEN:-}" ] || { echo "MEH_TEST_PROXY_SEEN is required" >&2; exit 2; }
	"$WORK/meh-test" proxy-server "$WORK/www" "$MEH_TEST_PROXY_PORT" "$MEH_TEST_PROXY_SEEN" >/dev/null 2>&1 &
	PROXY_PID=$!
fi
cleanup() {
	kill "$SERVER_PID" 2>/dev/null || true
	wait "$SERVER_PID" 2>/dev/null || true
	if [ -n "$PROXY_PID" ]; then
		kill "$PROXY_PID" 2>/dev/null || true
		wait "$PROXY_PID" 2>/dev/null || true
	fi
	rm -rf "$WORK"
}
trap cleanup EXIT
sleep 1
URL="http://127.0.0.1:$PORT/fake.tgz"

fail() {
	echo "FAIL: $*" >&2
	exit 1
}

# The catalog lists the bundled toolchains.
"$MEH" tool list | grep -q "toolchain.aarch64-linux-musl" || fail "catalog missing aarch64 toolchain"

# Install with a good checksum.
"$MEH" tool install toolchain.aarch64-linux-musl --url "$URL" --sha256 "$SHA" | grep -q "installed toolchain.aarch64-linux-musl" || fail "install did not report success"
"$MEH" tool status toolchain.aarch64-linux-musl | grep -q ": ok" || fail "status not ok after install"
"$MEH" tool list | grep "toolchain.aarch64-linux-musl" | grep -q "installed" || fail "list does not show installed"
"$MEH" cache plugins | grep -q "toolchain.aarch64-linux-musl@" || fail "cache plugins does not list the install"
set -- "$PLUGIN_DIR"/toolchain.aarch64-linux-musl@*
[ "$#" -eq 1 ] && [ -f "$1/manifest.json" ] || fail "manifest.json missing"
installed=$1

# A second install is a no-op, not an error.
"$MEH" tool install toolchain.aarch64-linux-musl --url "$URL" --sha256 "$SHA" | grep -q "already installed" || fail "second install did not report already installed"

# A failed reinstall preserves the old payload. A verified reinstall replaces it.
touch "$installed/old-install"
if "$MEH" tool install --reinstall toolchain.aarch64-linux-musl --url "$URL" --sha256 "0000000000000000000000000000000000000000000000000000000000000000" 2>/dev/null; then
	fail "corrupt reinstall did not fail"
fi
[ -f "$installed/old-install" ] || fail "failed reinstall lost the old install"
"$MEH" tool install --reinstall toolchain.aarch64-linux-musl --url "$URL" --sha256 "$SHA" >/dev/null || fail "verified reinstall failed"
[ -f "$installed/manifest.json" ] && [ ! -e "$installed/old-install" ] || fail "verified reinstall did not replace the old install"

# A corrupt checksum is rejected and leaves nothing installed.
"$MEH" tool remove toolchain.aarch64-linux-musl >/dev/null || fail "remove failed"
if "$MEH" tool install toolchain.aarch64-linux-musl --url "$URL" --sha256 "0000000000000000000000000000000000000000000000000000000000000000" 2>/dev/null; then
	fail "corrupt checksum install did not fail"
fi
"$MEH" tool status toolchain.aarch64-linux-musl | grep -q "not installed" || fail "corrupt install left something behind"

# Remove works and status reflects it.
"$MEH" tool install toolchain.aarch64-linux-musl --url "$URL" --sha256 "$SHA" >/dev/null || fail "reinstall failed"
"$MEH" tool remove toolchain.aarch64-linux-musl | grep -q "removed toolchain.aarch64-linux-musl" || fail "remove did not report success"
"$MEH" tool status toolchain.aarch64-linux-musl | grep -q "not installed" || fail "status not not-installed after remove"

if [ "${MEH_TEST_PROXY_MODE:-}" = "required" ]; then
	[ -s "$MEH_TEST_PROXY_SEEN" ] || fail "download did not use the configured HTTP proxy"
fi
if [ "${MEH_TEST_PROXY_MODE:-}" = "excluded" ]; then
	[ ! -e "$MEH_TEST_PROXY_SEEN" ] || fail "NO_PROXY did not bypass the configured HTTP proxy"
fi

echo "meh tool local-server round-trip ok"
