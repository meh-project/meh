#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
seed=${MEH_STAGE1:-${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/mehc}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-fixpoint.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "fixpoint_test: $*" >&2
	exit 1
}

[ -x "$seed" ] || fail "stage1 compiler not found: $seed"

SELFHOST_SCRIPTS_DIR=$root/scripts
. "$SELFHOST_SCRIPTS_DIR/selfhost-lib.sh"
MEH_SELFHOST_STATIC=1 selfhost_verify "$root" "$seed" "$tmp/generations"
echo 'fixpoint_test: ok'
