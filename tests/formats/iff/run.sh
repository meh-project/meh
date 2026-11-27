#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../../.." && pwd)
compiler=${1:?usage: run.sh COMPILER}
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-iff.XXXXXX")
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$work"; else printf 'IFF test artefacts: %s\n' "$work" >&2; fi
}
trap cleanup EXIT
export MEH_CACHE_DIR="$work/cache"
"$compiler" build "$root/tests/formats/iff/main.meh" --stdlib "$root/stdlib" --static-runtime --static-stdlib -o "$work/check"
"$work/check"
"$compiler" build "$root/tests/formats/iff/freestanding/main.meh" --stdlib "$root/stdlib" \
	--target ennui/arm64 --runtime none --format pooka --entry mehfn.ParseHeader -o "$work/freestanding"
test -s "$work/freestanding.pook"
