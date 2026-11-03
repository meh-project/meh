#!/bin/sh
set -eu

compiler=${1:?usage: darwin_arm64_raw_managed_slots_test.sh COMPILER STDLIB}
stdlib=${2:?usage: darwin_arm64_raw_managed_slots_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
timeout=$(command -v gtimeout || command -v timeout || true)
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] || {
	echo 'darwin_arm64_raw_managed_slots_test: compiler, stdlib and timeout are required' >&2
	exit 1
}

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
fixture="$root/tests/toolchain/fixtures/raw_managed_slots.meh"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-darwin-arm64-raw-managed.XXXXXX")
cleanup()
{
	status=$?
	trap - EXIT
	if [ "$status" -eq 0 ]; then rm -rf "$tmp"; else echo "darwin_arm64_raw_managed_slots_test: artifacts preserved in $tmp" >&2; fi
	exit "$status"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
cat > "$tmp/expected.stdout" <<'EOF'
old class retained: 1
named class deaths: 2
fresh class stored: 3
class deaths: 3
old interface retained: 4
interface deaths: 6
old string retained: raw named 1
fresh string stored: raw fresh 3
raw managed slots ok
EOF
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"

for backend in llvm darwin-arm64; do
	MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/$backend-cache" \
		"$timeout" -k 10 90 "$compiler" build "$fixture" -o "$tmp/$backend" \
		--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --force \
		> "$tmp/$backend.build.log" 2>&1 || {
		cat "$tmp/$backend.build.log" >&2
		echo "darwin_arm64_raw_managed_slots_test: $backend build failed" >&2
		exit 1
	}
	set +e
	MEH_LEAK=1 "$timeout" -k 5 10 "$tmp/$backend" > "$tmp/$backend.stdout" 2> "$tmp/$backend.stderr"
	rc=$?
	set -e
	printf '%s\n' "$rc" > "$tmp/$backend.status"
	if [ "$rc" -ne 0 ] || ! cmp -s "$tmp/expected.stdout" "$tmp/$backend.stdout" || ! cmp -s "$tmp/expected.stderr" "$tmp/$backend.stderr"; then
		cat "$tmp/$backend.stdout" "$tmp/$backend.stderr" >&2
		echo "darwin_arm64_raw_managed_slots_test: $backend runtime differed (status $rc)" >&2
		exit 1
	fi
done

MEH_BACKEND= MEH_CACHE_DIR="$tmp/darwin-arm64-cache" \
	"$timeout" -k 10 90 "$compiler" build "$fixture" -o "$tmp/darwin-arm64" \
	--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --force --verbose \
	> "$tmp/darwin-arm64.warm.log" 2>&1 || { cat "$tmp/darwin-arm64.warm.log" >&2; exit 1; }
if grep -Eq '(^|/)(llvm-mc|opt|llc)( |$)' "$tmp/darwin-arm64.warm.log"; then
	cat "$tmp/darwin-arm64.warm.log" >&2
	echo 'darwin_arm64_raw_managed_slots_test: direct warm build invoked opt or llc' >&2
	exit 1
fi

echo 'darwin_arm64_raw_managed_slots_test: managed raw slots pass both backends'
