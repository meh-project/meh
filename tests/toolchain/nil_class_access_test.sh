#!/bin/sh
set -eu
ulimit -c 0
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: nil_class_access_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
tmp=$(mktemp -d /tmp/meh-nil-class.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Nil class artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
bound=$(command -v gtimeout || command -v timeout)
export MEH_CACHE_DIR="$tmp/cache"
source="$root/tests/toolchain/fixtures/nil_class_access/main.meh"
for backend in '' llvm; do
	for policy in ${MEH_NIL_POLICIES:-normal debug sanitised}; do
		set --
		case "$policy" in debug) set -- --debug-info ;; sanitised) set -- --sanitize=undefined ;; esac
		if ! MEH_BACKEND="$backend" "$bound" -k 5 300 "$compiler" build "$source" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib --force "$@" -o "$tmp/check" > "$tmp/build.log" 2>&1; then cat "$tmp/build.log" >&2; exit 1; fi
		MEH_LEAK=1 MEHPROCS=1 "$bound" -k 2 15 "$tmp/check" 0 > "$tmp/stdout" 2> "$tmp/stderr" || { cat "$tmp/stdout" "$tmp/stderr" >&2; exit 1; }
		printf 'nil class controls passed\n' | cmp - "$tmp/stdout"
		printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' | cmp - "$tmp/stderr"
		for mode in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
			status=0
			MEHPROCS=1 "$bound" -k 2 15 "$tmp/check" "$mode" > "$tmp/stdout" 2> "$tmp/stderr" || status=$?
			[ "$status" = 134 ] || { cat "$tmp/stdout" "$tmp/stderr" >&2; printf '%s/%s/%s exited %s\n' "${backend:-native}" "$policy" "$mode" "$status" >&2; exit 1; }
			location='nil dereference at .*main.meh:[0-9]+'
			if [ "$backend/$policy" = llvm/normal ]; then location='nil dereference at source:[0-9]+'; fi
			grep -Eq "$location" "$tmp/stderr" || { cat "$tmp/stderr" >&2; exit 1; }
			if [ "$mode" = 10 ]; then printf 'receiver\n' | cmp - "$tmp/stdout"; else test ! -s "$tmp/stdout"; fi
		done
		printf 'Nil class access: %s/%s passed\n' "${backend:-native}" "$policy"
	done
done
