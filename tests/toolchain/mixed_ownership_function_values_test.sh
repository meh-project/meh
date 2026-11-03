#!/bin/sh
set -eu
compiler=${1:?usage: mixed_ownership_function_values_test.sh COMPILER STDLIB}
stdlib=${2:?usage: mixed_ownership_function_values_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
timeout=$(command -v gtimeout || command -v timeout || true)
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] || {
	echo 'mixed_ownership_function_values_test: compiler, stdlib and timeout are required' >&2
	exit 1
}
case "$(uname -s):$(uname -m)" in
	Darwin:arm64|Darwin:aarch64) backends='darwin-arm64 llvm' ;;
	*) backends=llvm ;;
esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
fixtures=$root/tests/toolchain/fixtures/mixed_ownership_function_values
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-mixed-function-values.XXXXXX")
cleanup()
{
	rc=$?
	trap - EXIT
	if [ "$rc" -eq 0 ]; then rm -rf "$tmp"
	else echo "mixed function-value evidence: $tmp" >&2; fi
	exit "$rc"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
printf 'mixed ownership callbacks ok\n' > "$tmp/expected.stdout"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"

for backend in $backends; do
	if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/$backend-cache" \
		"$timeout" -k 5 90 "$compiler" build "$fixtures/main.meh" -o "$tmp/$backend" \
		--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --force --verbose \
		> "$tmp/$backend.build.log" 2>&1; then
		cat "$tmp/$backend.build.log" >&2; exit 1
	fi
	set +e
	MEH_LEAK=1 "$timeout" -k 2 10 "$tmp/$backend" > "$tmp/$backend.stdout" 2> "$tmp/$backend.stderr"
	rc=$?
	set -e
	if [ "$rc" -ne 0 ] || ! cmp -s "$tmp/expected.stdout" "$tmp/$backend.stdout" ||
		! cmp -s "$tmp/expected.stderr" "$tmp/$backend.stderr"; then
		cat "$tmp/$backend.stdout" "$tmp/$backend.stderr" >&2
		echo "mixed_ownership_function_values_test: $backend output differed (status $rc)" >&2
		exit 1
	fi
	if [ "$backend" = darwin-arm64 ]; then
		# Isolate application emission from the cold static runtime build.
		if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_BACKEND_OBJECT_ONLY=1 MEH_CACHE_DIR="$tmp/$backend-cache" \
			"$timeout" -k 5 90 "$compiler" build "$fixtures/main.meh" -o "$tmp/application.o" \
			--stdlib "$stdlib" --force --verbose > "$tmp/application.build.log" 2>&1; then
			cat "$tmp/application.build.log" >&2; exit 1
		fi
		if grep -E '(^|[ /])(llvm-mc|opt|llc)([[:space:]]|$)' "$tmp/application.build.log" >/dev/null; then
			cat "$tmp/application.build.log" >&2; exit 1
		fi
	fi
	for kind in moved-typed moved-inferred duplicate-typed duplicate-inferred borrowed-take; do
		source=$fixtures/negative-$kind.meh
		set +e
		MEH_BACKEND="${backend#darwin-arm64}" MEH_BACKEND_OBJECT_ONLY=1 MEH_CACHE_DIR="$tmp/$backend-reject-cache" \
			"$timeout" -k 5 60 "$compiler" build "$source" -o "$tmp/$backend-$kind.o" \
			--stdlib "$stdlib" --force > "$tmp/$backend-$kind.log" 2>&1
		rc=$?
		set -e
		if [ "$rc" -eq 0 ] || [ "$rc" -eq 124 ] || [ "$rc" -eq 137 ] ||
			[ -e "$tmp/$backend-$kind.o" ] || ! grep -Fq "$source:" "$tmp/$backend-$kind.log" ||
			! grep -Eiq 'moved|consumed|borrowed|ownership' "$tmp/$backend-$kind.log"; then
			cat "$tmp/$backend-$kind.log" >&2
			echo "mixed_ownership_function_values_test: $backend failed to diagnose $kind" >&2
			exit 1
		fi
	done
done
echo 'mixed ownership function values: take/borrow/scalar and two-take callbacks, exact destruction, zero leaks and source-labelled rejections pass'
