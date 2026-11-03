#!/bin/sh
set -eu
compiler=${1:?usage: lexical_coroutine_scopes_test.sh COMPILER STDLIB}
stdlib=${2:?usage: lexical_coroutine_scopes_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
case "$(uname -s):$(uname -m)" in
	Darwin:arm64|Darwin:aarch64) backends='darwin-arm64 llvm' ;;
	*) backends=llvm ;;
esac
timeout=$(command -v gtimeout || command -v timeout || true)
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] || {
	echo 'lexical_coroutine_scopes_test: compiler, stdlib and timeout are required' >&2
	exit 1
}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
fixture="$root/tests/toolchain/fixtures/lexical_coroutine_scopes/main.meh"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-lexical-coroutine-scopes.XXXXXX")
cleanup()
{
	status=$?
	trap - EXIT
	if [ "$status" -eq 0 ]; then
		rm -rf "$tmp"
	else
		echo "lexical_coroutine_scopes_test: failure artifacts preserved in $tmp" >&2
	fi
	exit "$status"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
printf 'lexical coroutine scopes ok\n' > "$tmp/expected.stdout"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"
for backend in $backends; do
	for workers in 1 4; do
		name="$backend-$workers"
		if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/$name-cache" "$timeout" -k 10 90 "$compiler" \
			build "$fixture" -o "$tmp/$name" --stdlib "$stdlib" --runtime full \
			--static-runtime --static-stdlib --workers "$workers" --force > "$tmp/$name.build.log" 2>&1; then
			cat "$tmp/$name.build.log" >&2
			echo "lexical_coroutine_scopes_test: $name build failed" >&2
			exit 1
		fi
		if ! MEHPROCS="$workers" MEH_LEAK=1 "$timeout" -k 5 10 "$tmp/$name" \
			> "$tmp/$name.stdout" 2> "$tmp/$name.stderr"; then
			cat "$tmp/$name.stdout" "$tmp/$name.stderr" >&2
			echo "lexical_coroutine_scopes_test: $name run failed" >&2
			exit 1
		fi
		if ! cmp "$tmp/expected.stdout" "$tmp/$name.stdout" || ! cmp "$tmp/expected.stderr" "$tmp/$name.stderr"; then
			diff -u "$tmp/expected.stdout" "$tmp/$name.stdout" >&2 || true
			diff -u "$tmp/expected.stderr" "$tmp/$name.stderr" >&2 || true
			echo "lexical_coroutine_scopes_test: $name output or leak report differs" >&2
			exit 1
		fi
		if [ "$workers" = 4 ]; then
			# Completion and scope-lock frames run after user code returns. Small
			# arenas must retain runtime stack checks, including in static archives.
			for arena in 0 1; do
				trial=0
				while [ "$trial" -lt 10 ]; do
					trial=$((trial + 1))
					if ! MEH_ARENA="$arena" MEH_ARENA_SIZE=1536 MEHPROCS=4 MEH_LEAK=1 \
						"$timeout" -k 5 10 "$tmp/$name" > "$tmp/$name.stdout" 2> "$tmp/$name.stderr"; then
						cat "$tmp/$name.stdout" "$tmp/$name.stderr" >&2
						echo "lexical_coroutine_scopes_test: $name arena=$arena trial=$trial failed" >&2
						exit 1
					fi
					cmp "$tmp/expected.stdout" "$tmp/$name.stdout"
					cmp "$tmp/expected.stderr" "$tmp/$name.stderr"
				done
			done
		fi
	done
done
echo 'lexical_coroutine_scopes_test: branch, nested, loop continue/break and return scopes join children at one and four workers'
