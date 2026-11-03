#!/bin/sh
set -eu
compiler=${1:?usage: captured_coroutine_scratch_test.sh COMPILER STDLIB}
stdlib=${2:?usage: captured_coroutine_scratch_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
timeout=$(command -v gtimeout || command -v timeout || true)
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] || {
	echo 'captured_coroutine_scratch_test: compiler, stdlib and timeout are required' >&2
	exit 1
}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
fixture="$root/tests/toolchain/fixtures/captured_coroutine_scratch/main.meh"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-captured-coroutine-scratch.XXXXXX")
cleanup()
{
	status=$?
	trap - EXIT
	if [ "$status" -eq 0 ]; then
		rm -rf "$tmp"
	else
		echo "captured_coroutine_scratch_test: failure artifacts preserved in $tmp" >&2
	fi
	exit "$status"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
printf 'captured coroutine scratch ok\n' > "$tmp/expected.stdout"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"
export CC="$tmp/no-c-compiler" CXX="$tmp/no-cxx-compiler"
for backend in darwin-arm64 llvm; do
	binary="$tmp/$backend"
	if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/$backend-cache" "$timeout" -k 10 90 "$compiler" \
		build "$fixture" -o "$binary" --stdlib "$stdlib" --runtime full \
		--static-runtime --static-stdlib --force > "$binary.build.log" 2>&1; then
		cat "$binary.build.log" >&2
		echo "captured_coroutine_scratch_test: $backend build failed" >&2
		exit 1
	fi
	for workers in 1 4; do
		name="$backend-$workers"
		if ! MEHPROCS="$workers" MEH_LEAK=1 "$timeout" -k 5 10 "$binary" \
			> "$tmp/$name.stdout" 2> "$tmp/$name.stderr"; then
			cat "$tmp/$name.stdout" "$tmp/$name.stderr" >&2
			echo "captured_coroutine_scratch_test: $name run failed" >&2
			exit 1
		fi
		if ! cmp "$tmp/expected.stdout" "$tmp/$name.stdout" || ! cmp "$tmp/expected.stderr" "$tmp/$name.stderr"; then
			diff -u "$tmp/expected.stdout" "$tmp/$name.stdout" >&2 || true
			diff -u "$tmp/expected.stderr" "$tmp/$name.stderr" >&2 || true
			echo "captured_coroutine_scratch_test: $name output or leak report differs" >&2
			exit 1
		fi
	done
done
echo 'captured_coroutine_scratch_test: assigned and immediate function-value invokes retain captures and fit the scratch frame at one and four workers'
