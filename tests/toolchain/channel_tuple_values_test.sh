#!/bin/sh
set -eu

compiler=${1:?usage: channel_tuple_values_test.sh COMPILER STDLIB}
stdlib=${2:?usage: channel_tuple_values_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
timeout=$(command -v gtimeout || command -v timeout || true)
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] || {
	echo 'channel_tuple_values_test: compiler, stdlib and timeout are required' >&2
	exit 1
}

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
fixture="$root/tests/toolchain/channel_tuple_values.meh"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-channel-tuple-values.XXXXXX")
cleanup()
{
	status=$?
	trap - EXIT
	if [ "$status" -eq 0 ]; then
		rm -rf "$tmp"
	else
		echo "channel_tuple_values_test: failure artifacts preserved in $tmp" >&2
	fi
	exit "$status"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

printf 'generic tuple channel values ok\n' > "$tmp/expected.stdout"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"

for mode in normal asan; do
	sanitize_arg=
	if [ "$mode" = asan ]; then sanitize_arg=--sanitize=address; fi
	if ! MEH_CACHE_DIR="$tmp/cache-$mode" \
		"$timeout" -k 5 120 "$compiler" build "$fixture" \
		--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib \
		$sanitize_arg --force -o "$tmp/$mode" > "$tmp/$mode.build.log" 2>&1; then
		cat "$tmp/$mode.build.log" >&2
		echo "channel_tuple_values_test: native $mode build failed" >&2
		exit 1
	fi
	set +e
	if [ "$mode" = asan ]; then
		ASAN_OPTIONS=halt_on_error=1:abort_on_error=1 MEH_LEAK=1 \
			"$timeout" -k 5 20 "$tmp/$mode" > "$tmp/$mode.stdout" 2> "$tmp/$mode.stderr"
	else
		MEH_LEAK=1 "$timeout" -k 5 20 "$tmp/$mode" \
			> "$tmp/$mode.stdout" 2> "$tmp/$mode.stderr"
	fi
	rc=$?
	set -e
	if [ "$rc" -ne 0 ] || ! cmp -s "$tmp/expected.stdout" "$tmp/$mode.stdout" || \
		! cmp -s "$tmp/expected.stderr" "$tmp/$mode.stderr"; then
		cat "$tmp/$mode.stdout" "$tmp/$mode.stderr" >&2
		echo "channel_tuple_values_test: native $mode status/output/leak report mismatch (status $rc)" >&2
		exit 1
	fi
done

echo 'channel_tuple_values_test: native normal and ASan pass managed tuple-channel transfers with zero leaks'
