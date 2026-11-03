#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: coroutine_exit_status_test.sh COMPILER}
tmp=$(mktemp -d /tmp/meh-coroutine-exit.XXXXXX)
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Coroutine exit artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
timeout=$(command -v gtimeout || command -v timeout)
export MEH_CACHE_DIR="$tmp/cache"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"
for backend in '' llvm; do
	if ! MEH_BACKEND="$backend" "$compiler" build "$root/tests/toolchain/fixtures/coroutine_exit_status.meh" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib --strip never -o "$tmp/test" --force > "$tmp/build.log" 2>&1; then
		cat "$tmp/build.log" >&2; exit 1
	fi
	for workers in 1 4; do
		status=0
		MEHPROCS="$workers" MEH_LEAK=1 "$timeout" -k 2 15 "$tmp/test" > "$tmp/stdout" 2> "$tmp/stderr" || status=$?
		if [ "$status" != 37 ] || [ -s "$tmp/stdout" ] || ! cmp -s "$tmp/expected.stderr" "$tmp/stderr"; then
			cat "$tmp/stdout" "$tmp/stderr" >&2
			printf 'coroutine exit: expected 37, got %s (%s workers)\n' "$status" "$workers" >&2
			exit 1
		fi
	done
done
printf 'Coroutine exit: both backends preserve nonzero status through shutdown with no leaks\n'
