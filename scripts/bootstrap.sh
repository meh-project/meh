#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
. "$root/scripts/bootstrap-lib.sh"

output=
action=install
if [ "${1:-}" = --build-only ]; then
	if [ "$#" -ne 2 ] || [ -z "$2" ]; then
		printf 'Usage: %s --build-only OUTPUT\n' "$0" >&2
		exit 1
	fi
	case "$2" in /*) output=$2 ;; *) output="$PWD/$2" ;; esac
elif [ "${1:-}" = --build ]; then
	action=build
	shift
fi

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
if [ -n "$output" ]; then
	meh_build_seed_compiler "$seed" "$root" "$work" "$output"
	exit
fi
meh_build_seed_compiler "$seed" "$root" "$work" "$work/mehc"
cd "$root"
"$work/mehc" "$action" . "$@"
