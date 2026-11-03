#!/bin/sh
set -eu
compiler=${1:?usage: share_ownership_test.sh COMPILER STDLIB}
stdlib=${2:?usage: share_ownership_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
timeout=$(command -v gtimeout || command -v timeout || true)
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] || {
	echo 'share_ownership_test: compiler, stdlib and timeout are required' >&2
	exit 1
}
case "$(uname -s):$(uname -m)" in
	Darwin:arm64|Darwin:aarch64) backends='darwin-arm64 llvm' ;;
	*) backends=llvm ;;
esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
. "$root/scripts/bench-lib.sh"
bench_require_root "$root"
fixture="$MEH_BENCH_ROOT/darwin-arm64/share-ownership.meh"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-share-ownership.XXXXXX")
cleanup()
{
	status=$?
	trap - EXIT
	if [ "$status" -eq 0 ]; then
		rm -rf "$tmp"
	else
		echo "share_ownership_test: failure artifacts preserved in $tmp" >&2
	fi
	exit "$status"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
printf 'share ownership ok\n' > "$tmp/expected.stdout"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"

fail()
{
	echo "share_ownership_test: $*" >&2
	exit 1
}

for backend in $backends; do
	if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/cache-$backend" \
		"$timeout" -k 5 90 "$compiler" build "$fixture" -o "$tmp/$backend" \
		--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --force > "$tmp/$backend.build.log" 2>&1; then
		cat "$tmp/$backend.build.log" >&2
		fail "$backend share ownership fixture failed to build"
	fi
	set +e
	MEH_LEAK=1 "$timeout" -k 2 10 "$tmp/$backend" > "$tmp/$backend.stdout" 2> "$tmp/$backend.stderr"
	rc=$?
	set -e
	[ "$rc" -eq 0 ] || { cat "$tmp/$backend.stdout" "$tmp/$backend.stderr" >&2; fail "$backend exited with status $rc"; }
	cmp "$tmp/expected.stdout" "$tmp/$backend.stdout" || fail "$backend stdout differs"
	cmp "$tmp/expected.stderr" "$tmp/$backend.stderr" || fail "$backend leak report differs"
done
if [ "$backends" = 'darwin-arm64 llvm' ]; then
	cmp "$tmp/darwin-arm64.stdout" "$tmp/llvm.stdout" || fail 'backend stdout differs'
	cmp "$tmp/darwin-arm64.stderr" "$tmp/llvm.stderr" || fail 'backend leak report differs'
fi
echo 'share_ownership_test: shared records copy independently; fresh and named managed values retain correct ownership'
