#!/bin/sh
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
MEH=${MEH:-$ROOT/mehc/mehc}
TMP=$(mktemp -d "${TMPDIR:-/tmp}/meh-resolver-vectors.XXXXXX")
PIDS=""
cleanup()
{
	for pid in $PIDS; do kill "$pid" 2>/dev/null || true; done
	rm -rf "$TMP"
}
trap cleanup EXIT HUP INT TERM

export MEH_CACHE_DIR="$TMP/cache"
export MEH_RUNTIME="${MEH_RUNTIME:-${MEH_BOOTSTRAP_ROOT:-$ROOT/../meh-bootstrap}/v0/runtime/meh_runtime.cpp}"

"$MEH" build "$ROOT/tests/toolchain/resolver_vectors.meh" \
	-o "$TMP/resolver_vectors" --force >/dev/null
"$ROOT/tests/meh-test/build.sh" "$MEH" "$TMP/meh-test"

for mode in 0 1 2 3 4; do
	port=$((19201 + mode))
	ready="$TMP/ready-$mode"
	"$TMP/meh-test" dns-vectors "$mode" "$port" "$ready" \
		>"$TMP/server-$mode.log" 2>&1 &
	server=$!
	PIDS="$PIDS $server"
	for attempt in 1 2 3 4 5 6 7 8 9 10; do
		if test -f "$ready"; then break; fi
		sleep 0.01
	done
	if ! MEH_DNS_VECTOR_MODE="$mode" "$TMP/resolver_vectors" \
		>"$TMP/client-$mode.log" 2>&1; then
		cat "$TMP/client-$mode.log" >&2
		cat "$TMP/server-$mode.log" >&2
		exit 1
	fi
	if ! wait "$server"; then
		cat "$TMP/server-$mode.log" >&2
		exit 1
	fi
	if ! grep -q "resolver vector $mode ok" "$TMP/client-$mode.log"; then
		cat "$TMP/client-$mode.log" >&2
		exit 1
	fi
done

echo "resolver_vectors_test: ok"
