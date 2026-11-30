#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
builder=${1:?expected current compiler}
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-acceptance.XXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
DIST_SCRIPTS_DIR=$root/scripts
. "$DIST_SCRIPTS_DIR/dist-lib.sh"
sh "$root/scripts/check-build-size.sh"
MEH_SELFHOST_STATIC=1 selfhost_verify "$root" "$builder" "$work/fixpoint"
dist_smoke_stage2 "$work/fixpoint/second"
MEH_MEMORY_REPORT_DIR=$work/memory "$root/tests/memory/run.sh" "$work/fixpoint/second"
baseline=${MEH_BASELINE_BUILDER:-}
if [ -z "$baseline" ]; then
	revision=$(cat "$root/scripts/static-build-baseline")
	git clone --quiet --shared --no-checkout "$root" "$work/baseline-source"
	git -C "$work/baseline-source" checkout --quiet --detach "$revision"
	baseline=$work/baseline
	MEH_CACHE_DIR=$work/baseline-cache "$builder" build "$work/baseline-source/mehc" --stdlib "$work/baseline-source/stdlib" --static-runtime --static-stdlib -o "$baseline"
fi
"$root/scripts/check-static-build-time.sh" pinned "$baseline" "$work/fixpoint/second"
sh "$root/scripts/check-build-size.sh"
