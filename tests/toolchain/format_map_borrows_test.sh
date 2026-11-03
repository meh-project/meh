#!/bin/sh
set -eu
compiler=${1:?usage: format_map_borrows_test.sh COMPILER STDLIB}
stdlib=${2:?usage: format_map_borrows_test.sh COMPILER STDLIB}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
timeout=$(command -v gtimeout || command -v timeout || true)
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] || exit 1
tmp=$(mktemp -d /tmp/meh-format-map-borrows.XXXXXX)
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Map format borrow artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
case "$(uname -s):$(uname -m)" in
	Darwin:arm64|Darwin:aarch64) backends='native llvm' ;;
	*) backends=llvm ;;
esac
printf 'format map borrows ok\n' > "$tmp/expected.stdout"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"
for backend in $backends; do
	selected_backend=''; if [ "$backend" = llvm ]; then selected_backend=llvm; fi
	for mode in none address undefined thread; do
		set -- --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --force --opt=balanced
		if [ "$mode" != none ]; then set -- "$@" "--sanitize=$mode"; fi
		if ! env MEH_BACKEND="$selected_backend" MEH_CACHE_DIR="$tmp/$backend-$mode-cache" \
			"$timeout" -k 5 150 "$compiler" build "$root/tests/toolchain/fixtures/format_map_borrows.meh" "$@" -o "$tmp/probe" > "$tmp/build.log" 2>&1; then
			cat "$tmp/build.log" >&2; exit 1
		fi
		status=0
		env MEH_LEAK=1 "$timeout" -k 5 30 "$tmp/probe" > "$tmp/stdout" 2> "$tmp/stderr" || status=$?
		if [ "$status" != 0 ]; then
			printf 'failed map format borrows: %s %s (status %s)\n' "$backend" "$mode" "$status" >&2
			cat "$tmp/stdout" "$tmp/stderr" >&2; exit 1
		fi
		cmp "$tmp/expected.stdout" "$tmp/stdout"
		cmp "$tmp/expected.stderr" "$tmp/stderr"
		printf 'map format borrows: %s %s key/value/error passed with stable references and zero leaks\n' "$backend" "$mode"
	done
done
