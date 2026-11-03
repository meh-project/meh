#!/bin/sh
set -eu

compiler=${1:?usage: direct_channel_scalar_tuple_test.sh COMPILER STDLIB}
stdlib=${2:?usage: direct_channel_scalar_tuple_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
timeout=$(command -v gtimeout || command -v timeout || true)
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] || {
	echo 'direct_channel_scalar_tuple_test: compiler, stdlib and timeout are required' >&2
	exit 1
}

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
fixture="$root/tests/toolchain/direct_channel_scalar_tuple.meh"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-direct-channel-scalar-tuple.XXXXXX")
cleanup()
{
	status=$?
	trap - EXIT
	if [ "$status" -eq 0 ]; then rm -rf "$tmp"; else echo "direct_channel_scalar_tuple_test: artifacts preserved in $tmp" >&2; fi
	exit "$status"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

printf 'direct scalar tuple channels ok\n' > "$tmp/expected.stdout"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"

run_backend()
{
	backend=$1
	MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/cache-$backend" \
		"$timeout" -k 5 120 "$compiler" build "$fixture" \
		--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib \
		--force -o "$tmp/$backend" > "$tmp/$backend.build.log" 2>&1 || {
		cat "$tmp/$backend.build.log" >&2
		echo "direct_channel_scalar_tuple_test: $backend build failed" >&2
		exit 1
	}
	set +e
	MEH_LEAK=1 "$timeout" -k 5 20 "$tmp/$backend" > "$tmp/$backend.stdout" 2> "$tmp/$backend.stderr"
	rc=$?
	set -e
	if [ "$rc" -ne 0 ] || ! cmp -s "$tmp/expected.stdout" "$tmp/$backend.stdout" || ! cmp -s "$tmp/expected.stderr" "$tmp/$backend.stderr"; then
		cat "$tmp/$backend.stdout" "$tmp/$backend.stderr" >&2
		echo "direct_channel_scalar_tuple_test: $backend output/status/leak report mismatch (status $rc)" >&2
		exit 1
	fi
}

run_backend llvm
if [ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || [ "$(uname -s):$(uname -m)" = Darwin:aarch64 ]; then
	run_backend darwin-arm64
else
	echo 'direct_channel_scalar_tuple_test: LLVM passed; direct execution requires Darwin/arm64'
	exit 0
fi

echo 'direct_channel_scalar_tuple_test: LLVM and direct buffered, closed and coroutine-driven tuple channels pass with zero leaks'
