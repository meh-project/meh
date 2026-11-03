#!/bin/sh
set -eu

compiler=${1:?usage: manual_interface_ownership_test.sh COMPILER STDLIB}
stdlib=${2:?usage: manual_interface_ownership_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
timeout=$(command -v gtimeout || command -v timeout || true)
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] || {
	echo 'manual_interface_ownership_test: compiler, stdlib and timeout are required' >&2
	exit 1
}

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
fixture="$root/tests/toolchain/fixtures/manual_interface_ownership"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-manual-interface-ownership.XXXXXX")
cleanup()
{
	status=$?
	trap - EXIT
	if [ "$status" -eq 0 ]; then
		rm -rf "$tmp"
	else
		echo "manual_interface_ownership_test: failure artifacts preserved in $tmp" >&2
	fi
	exit "$status"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

cat > "$tmp/expected.stdout" <<'EOF_EXPECTED'
notes after void 6
notes after copy 12
notes after many 18
deaths before clear: 4
deaths after clear: 6
manual interface adapter ok
EOF_EXPECTED
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"

backends=llvm
case "$(uname -s):$(uname -m)" in
	Darwin:arm64|Darwin:aarch64) backends='darwin-arm64 llvm' ;;
esac
for backend in $backends; do
	if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/$backend-cache" \
		"$timeout" -k 10 90 "$compiler" build "$fixture/main.meh" \
		--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --force \
		-o "$tmp/$backend" > "$tmp/$backend.build.log" 2>&1; then
		cat "$tmp/$backend.build.log" >&2
		echo "manual_interface_ownership_test: $backend build failed" >&2
		exit 1
	fi
	set +e
	MEH_LEAK=1 "$timeout" -k 5 10 "$tmp/$backend" > "$tmp/$backend.stdout" 2> "$tmp/$backend.stderr"
	rc=$?
	set -e
	if [ "$rc" -ne 0 ]; then
		cat "$tmp/$backend.stdout" "$tmp/$backend.stderr" >&2
		echo "manual_interface_ownership_test: $backend runtime failed with status $rc" >&2
		exit 1
	fi
	if ! cmp "$tmp/expected.stdout" "$tmp/$backend.stdout" || ! cmp "$tmp/expected.stderr" "$tmp/$backend.stderr"; then
		diff -u "$tmp/expected.stdout" "$tmp/$backend.stdout" >&2 || true
		diff -u "$tmp/expected.stderr" "$tmp/$backend.stderr" >&2 || true
		echo "manual_interface_ownership_test: $backend output or leak report differs" >&2
		exit 1
	fi
done

echo 'manual_interface_ownership_test: interface adapter ownership pass'
