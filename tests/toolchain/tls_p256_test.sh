#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?compiler executable required}
stdlib=${2:-$root/stdlib}
export TMPDIR=${TMPDIR:-/tmp/meh-build}
mkdir -p "$TMPDIR"
work=$(mktemp -d "$TMPDIR/tls-p256.XXXXXX")
trap 'rm -rf "$work"' EXIT
fixture="$root/tests/toolchain/fixtures/tls_p256"
go build -o "$work/peer" "$fixture/peer.go"
for backend in '' llvm; do
	MEH_BACKEND="$backend" MEH_CACHE_DIR="$work/cache" "$compiler" build "$fixture/client.meh" --stdlib "$stdlib" \
		--static-runtime --static-stdlib -o "$work/client"
	"$work/peer" "$work/root.pem" "$work/client"
done
