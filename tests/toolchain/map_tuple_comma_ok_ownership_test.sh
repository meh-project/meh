#!/bin/sh
set -eu

seed=${1:?usage: map_tuple_comma_ok_ownership_test.sh STAGE1_COMPILER STDLIB}
stdlib=${2:?usage: map_tuple_comma_ok_ownership_test.sh STAGE1_COMPILER STDLIB}
case "$seed" in /*) ;; *) seed="$PWD/$seed" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
timeout=$(command -v gtimeout || command -v timeout || true)
[ -x "$seed" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] || {
	echo 'map_tuple_comma_ok_ownership_test: stage1 compiler, stdlib and timeout are required' >&2
	exit 1
}

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
fixture="$root/tests/toolchain/map_tuple_comma_ok_ownership.meh"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-map-tuple-comma-ok.XXXXXX")
cleanup()
{
	status=$?
	trap - EXIT
	if [ "$status" -eq 0 ]; then
		rm -rf "$tmp"
	else
		echo "map_tuple_comma_ok_ownership_test: failure artifacts preserved in $tmp" >&2
	fi
	exit "$status"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

compiler="$tmp/mehc"
if ! MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" MEH_CACHE_DIR="$tmp/bootstrap-cache" MEH_BACKEND=llvm \
	"$timeout" -k 5 240 "$seed" build "$root/mehc" --stdlib "$stdlib" --force -o "$compiler" \
	>"$tmp/bootstrap.log" 2>&1; then
	cat "$tmp/bootstrap.log" >&2
	echo 'map_tuple_comma_ok_ownership_test: could not build self-hosted compiler' >&2
	exit 1
fi

backends=${MEH_MAP_TUPLE_COMMA_OK_BACKENDS:-llvm}
printf 'managed tuple comma-ok map ownership ok: 6\n' > "$tmp/expected.stdout"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"
for backend in $backends; do
	for mode in normal asan; do
		sanitize_arg=
		if [ "$mode" = asan ]; then sanitize_arg=--sanitize=address; fi
		output="$tmp/$backend-$mode"
		if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$output-cache" \
			"$timeout" -k 5 120 "$compiler" build "$fixture" \
			--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib \
			$sanitize_arg --force -o "$output" > "$output.build.log" 2>&1; then
			cat "$output.build.log" >&2
			echo "map_tuple_comma_ok_ownership_test: $backend $mode build failed" >&2
			exit 1
		fi
		set +e
		ASAN_OPTIONS=halt_on_error=1:abort_on_error=1 MEH_LEAK=1 \
			"$timeout" -k 5 20 "$output" > "$output.stdout" 2> "$output.stderr"
		rc=$?
		set -e
		if [ "$rc" -ne 0 ] || ! cmp -s "$tmp/expected.stdout" "$output.stdout" || \
			! cmp -s "$tmp/expected.stderr" "$output.stderr"; then
			cat "$output.stdout" "$output.stderr" >&2
			echo "map_tuple_comma_ok_ownership_test: $backend $mode status/output/leak report mismatch (status $rc)" >&2
			exit 1
		fi
	done
done

echo "map_tuple_comma_ok_ownership_test: $backends normal and ASan runs pass with six destructions and zero leaks"
