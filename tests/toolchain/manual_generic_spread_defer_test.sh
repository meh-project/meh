#!/bin/sh
set -eu

compiler=${1:?usage: manual_generic_spread_defer_test.sh COMPILER STDLIB}
stdlib=${2:?usage: manual_generic_spread_defer_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
timeout=$(command -v gtimeout || command -v timeout || true)
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] || {
	echo 'manual_generic_spread_defer_test: compiler, stdlib and timeout are required' >&2
	exit 1
}

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
fixture="$root/tests/toolchain/fixtures/manual_generic_spread_defer/main.meh"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-manual-generic-spread-defer.XXXXXX")
cleanup()
{
	status=$?
	trap - EXIT
	if [ "$status" -eq 0 ]; then
		rm -rf "$tmp"
	else
		echo "manual_generic_spread_defer_test: failure artifacts preserved in $tmp" >&2
	fi
	exit "$status"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

printf '1\n1\n5\nname-2\n3\nname-1\nexplicit type\n' > "$tmp/expected.stdout"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"
backends=llvm
case "$(uname -s):$(uname -m)" in
	Darwin:arm64|Darwin:aarch64) backends="$backends darwin-arm64" ;;
esac
for backend in $backends; do
	for sanitizer in none address undefined thread; do
		label="$backend-$sanitizer"
		set -- "$fixture" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --force
		if [ "$sanitizer" != none ]; then set -- "$@" "--sanitize=$sanitizer"; fi
		set -- "$@" -o "$tmp/$label"
		if MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/$label-cache" "$timeout" -k 5 120 "$compiler" build "$@" >"$tmp/$label.build.log" 2>&1; then :
		else
			cat "$tmp/$label.build.log" >&2
			echo "manual_generic_spread_defer_test: $label build failed" >&2
			exit 1
		fi
		if MEH_LEAK=1 "$timeout" -k 5 20 "$tmp/$label" >"$tmp/$label.stdout" 2>"$tmp/$label.stderr"; then :
		else
			rc=$?
			cat "$tmp/$label.stdout" "$tmp/$label.stderr" >&2
			echo "manual_generic_spread_defer_test: $label exited with status $rc" >&2
			exit 1
		fi
		if ! cmp "$tmp/expected.stdout" "$tmp/$label.stdout" || ! cmp "$tmp/expected.stderr" "$tmp/$label.stderr"; then
			diff -u "$tmp/expected.stdout" "$tmp/$label.stdout" >&2 || true
			diff -u "$tmp/expected.stderr" "$tmp/$label.stderr" >&2 || true
			echo "manual_generic_spread_defer_test: $label output or leak report differs" >&2
			exit 1
		fi
	done
done

echo 'manual_generic_spread_defer_test: inferred generic spread capture pass'
