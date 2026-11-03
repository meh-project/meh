#!/bin/sh
set -eu

compiler=${1:?usage: nested_channel_collections_test.sh COMPILER STDLIB}
stdlib=${2:?usage: nested_channel_collections_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
case "$(uname -s):$(uname -m)" in
	Darwin:arm64|Darwin:aarch64) backends='darwin-arm64 llvm' ;;
	*) echo 'nested_channel_collections_test: omitted (requires Darwin/arm64)'; exit 0 ;;
esac
timeout=$(command -v gtimeout || command -v timeout || true)
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] || {
	echo 'nested_channel_collections_test: compiler, stdlib and timeout are required' >&2
	exit 1
}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
source="$root/tests/toolchain/fixtures/nested_channel_collections/main.meh"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-nested-channel-collections.XXXXXX")
cleanup()
{
	rc=$?
	if [ "$rc" -eq 0 ]; then
		rm -rf "$tmp"
	else
		echo "nested_channel_collections_test: logs preserved in $tmp" >&2
	fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
printf 'nested channel collections ok\n' > "$tmp/expected.stdout"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"

for backend in $backends; do
	if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/cache-$backend" \
		"$timeout" -k 5 90 "$compiler" build "$source" --stdlib "$stdlib" \
		--runtime full --static-runtime --static-stdlib --force \
		-o "$tmp/$backend" > "$tmp/$backend.build.log" 2>&1; then
		cat "$tmp/$backend.build.log" >&2
		echo "nested_channel_collections_test: $backend build failed" >&2
		exit 1
	fi
	if MEH_LEAK=1 "$timeout" -k 2 10 "$tmp/$backend" > "$tmp/$backend.stdout" 2> "$tmp/$backend.stderr"; then :
	else
		rc=$?
		cat "$tmp/$backend.stdout" "$tmp/$backend.stderr" >&2
		echo "nested_channel_collections_test: $backend exited $rc" >&2
		exit 1
	fi
	if ! cmp "$tmp/expected.stdout" "$tmp/$backend.stdout" || ! cmp "$tmp/expected.stderr" "$tmp/$backend.stderr"; then
		cat "$tmp/$backend.stdout" "$tmp/$backend.stderr" >&2
		echo "nested_channel_collections_test: $backend output or leak report differs" >&2
		exit 1
	fi
done

echo 'nested_channel_collections_test: moved nested channels, list/map ownership and recursive destruction pass'
