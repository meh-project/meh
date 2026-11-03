#!/bin/sh
set -eu

compiler=${1:?usage: borrowed_class_function_tuple_test.sh COMPILER STDLIB}
stdlib=${2:?usage: borrowed_class_function_tuple_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
timeout=$(command -v gtimeout || command -v timeout || true)
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] || {
	echo 'borrowed_class_function_tuple_test: compiler, stdlib and timeout are required' >&2
	exit 1
}

case "$(uname -s):$(uname -m)" in
	Darwin:arm64|Darwin:aarch64) backends='darwin-arm64 llvm' ;;
	*) backends=llvm ;;
esac

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
source="$root/tests/toolchain/fixtures/borrowed_class_function_tuple/main.meh"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-borrowed-class-function-tuple.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM
printf 'borrowed class callback tuple ok\n' > "$tmp/expected.stdout"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"

for backend in $backends; do
	for sanitizer in none address undefined thread; do
		label="$backend-$sanitizer"
		set -- "$source" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --force
		if [ "$sanitizer" != none ]; then set -- "$@" "--sanitize=$sanitizer"; fi
		set -- "$@" -o "$tmp/$label"
		if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/cache-$label" \
			"$timeout" -k 5 90 "$compiler" build "$@" > "$tmp/$label.build.log" 2>&1; then
			cat "$tmp/$label.build.log" >&2
			echo "borrowed_class_function_tuple_test: $label build failed" >&2
			exit 1
		fi
		if MEH_LEAK=1 "$timeout" -k 2 10 "$tmp/$label" > "$tmp/$label.stdout" 2> "$tmp/$label.stderr"; then :
		else
			rc=$?
			cat "$tmp/$label.stdout" "$tmp/$label.stderr" >&2
			echo "borrowed_class_function_tuple_test: $label exited $rc" >&2
			exit 1
		fi
		if ! cmp "$tmp/expected.stdout" "$tmp/$label.stdout" ||
			! cmp "$tmp/expected.stderr" "$tmp/$label.stderr"; then
			cat "$tmp/$label.stdout" "$tmp/$label.stderr" >&2
			echo "borrowed_class_function_tuple_test: $label output or leak report differs" >&2
			exit 1
		fi
	done
done

for backend in $backends; do
	if MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/cache-reject-$backend" \
		"$timeout" -k 5 90 "$compiler" build \
		"$root/tests/reject/borrow_fnref_class_tuple.meh" --stdlib "$stdlib" \
		--runtime full --static-runtime --static-stdlib --force -o "$tmp/rejected" \
		> "$tmp/reject-$backend.log" 2>&1; then
		cat "$tmp/reject-$backend.log" >&2
		echo "borrowed_class_function_tuple_test: $backend accepted borrowed tuple transfer" >&2
		exit 1
	else
		rc=$?
	fi
	if [ "$rc" -eq 124 ] || [ "$rc" -eq 137 ] ||
		! grep -Fq "cannot transfer borrowed value 'value'" "$tmp/reject-$backend.log" ||
		! grep -Fq 'borrow_fnref_class_tuple.meh:4:' "$tmp/reject-$backend.log" ||
		[ -e "$tmp/rejected" ]; then
		cat "$tmp/reject-$backend.log" >&2
		echo "borrowed_class_function_tuple_test: $backend rejection was not source-labelled" >&2
		exit 1
	fi
done

echo 'borrowed_class_function_tuple_test: invocation aliases and borrowed captures pass; borrowed transfer rejected'
