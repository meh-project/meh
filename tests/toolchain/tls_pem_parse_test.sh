#!/bin/sh
# Assert the embedded roots and the platform CA bundle parse, including the EC
# certificates that once failed with "unsupported public-key algorithm".
# Skips when no platform bundle is installed.
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: tls_pem_parse_test.sh COMPILER}
pem=${MEH_TLS_CA_PEM:-/etc/ssl/cert.pem}

if [ ! -r "$pem" ]; then
	echo "pem parse: skipped (no platform CA bundle)"
	exit 0
fi

tmpd=$(mktemp -d)
trap 'rm -rf "$tmpd"' EXIT HUP INT TERM
timeout=$(command -v gtimeout || command -v timeout)

MEH_CACHE_DIR="$tmpd/cache" "$compiler" build \
	"$root/tests/toolchain/tls_pem_parse.meh" --stdlib "$root/stdlib" \
	-o "$tmpd/pem" --force >"$tmpd/build.log" 2>&1 || {
	tail -120 "$tmpd/build.log" >&2
	exit 1
}

set +e
MEH_TLS_CA_PEM="$pem" MEHPROCS=1 "$timeout" -k 2 30 "$tmpd/pem" >"$tmpd/run.log" 2>&1
status=$?
set -e
if [ "$status" -eq 2 ]; then
	echo "pem parse: skipped (platform bundle unavailable)"
	exit 0
fi
if [ "$status" -ne 0 ]; then
	cat "$tmpd/run.log" >&2
	exit 1
fi
cat "$tmpd/run.log"
