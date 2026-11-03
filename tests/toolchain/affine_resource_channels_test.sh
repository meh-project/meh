#!/bin/sh
set -eu

compiler=${1:?usage: affine_resource_channels_test.sh COMPILER STDLIB}
stdlib=${2:?usage: affine_resource_channels_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
timeout=$(command -v gtimeout || command -v timeout || true)
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] || {
	echo 'affine_resource_channels_test: compiler, stdlib and timeout are required' >&2
	exit 1
}

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
. "$root/scripts/bench-lib.sh"
bench_require_root "$root"
fixture="$MEH_BENCH_ROOT/darwin-arm64/affine_resource_channels.meh"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-affine-resource-channels.XXXXXX")
cleanup()
{
	status=$?
	trap - EXIT
	if [ "$status" -eq 0 ]; then
		rm -rf "$tmp"
	else
		echo "affine_resource_channels_test: failure artifacts preserved in $tmp" >&2
	fi
	exit "$status"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

backend=${MEH_BACKEND:-}
printf 'affine resource channels ok\n' > "$tmp/expected.stdout"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"
if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/cache" \
	"$timeout" -k 5 120 "$compiler" build "$fixture" \
	--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib \
	--sanitize=address --force -o "$tmp/positive" > "$tmp/build.log" 2>&1; then
	cat "$tmp/build.log" >&2
	echo "affine_resource_channels_test: ${backend:-default} fixture failed to build" >&2
	exit 1
fi

if MEH_LEAK=1 "$timeout" -k 2 20 "$tmp/positive" \
	> "$tmp/positive.stdout" 2> "$tmp/positive.stderr"; then :
	else
	rc=$?
	cat "$tmp/positive.stdout" "$tmp/positive.stderr" >&2
	echo "affine_resource_channels_test: ${backend:-default} fixture exited $rc" >&2
	exit 1
fi
if ! cmp -s "$tmp/expected.stdout" "$tmp/positive.stdout" || \
	! cmp -s "$tmp/expected.stderr" "$tmp/positive.stderr"; then
	cat "$tmp/positive.stdout" "$tmp/positive.stderr" >&2
	echo "affine_resource_channels_test: unexpected ${backend:-default} output or leak report" >&2
	exit 1
fi

echo "affine_resource_channels_test: ${backend:-default} moved buffer, mutex and waitgroup channel values pass ASan, including queued and closed sends"
