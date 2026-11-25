#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
. "$root/scripts/bootstrap-lib.sh"

seed=${MEH_STAGE1:-}
if [ -z "$seed" ]; then
	bootstrap=$(meh_bootstrap_root "$root")
	seed="$bootstrap/mehc"
	if [ ! -x "$seed" ]; then sh "$bootstrap/start.sh"; fi
fi
case "$seed" in /*) ;; *) seed="$PWD/$seed" ;; esac
if [ ! -x "$seed" ]; then
	printf 'error: bootstrap compiler is missing or cannot execute: %s\n' "$seed" >&2
	exit 1
fi

work=$(mktemp -d "${TMPDIR:-/tmp}/meh-bootstrap.XXXXXX")
trap 'rm -rf "$work"' 0
trap 'exit 1' HUP INT TERM
seed_args=$(meh_compiler_build_args "$seed")
cd "$root"
"$seed" build $seed_args mehc/ --stdlib "$root/stdlib" -o "$work/mehc"
"$work/mehc" install . "$@"
