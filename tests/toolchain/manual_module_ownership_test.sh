#!/bin/sh
set -eu

compiler=${1:?usage: manual_module_ownership_test.sh COMPILER STDLIB}
stdlib=${2:?usage: manual_module_ownership_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
timeout=$(command -v gtimeout || command -v timeout || true)
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] || {
	echo 'manual_module_ownership_test: compiler, stdlib and timeout are required' >&2
	exit 1
}

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
fixtures="$root/tests/toolchain/fixtures/manual_module_ownership"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-manual-module-ownership.XXXXXX")
cleanup()
{
	status=$?
	trap - EXIT
	if [ "$status" -eq 0 ]; then
		rm -rf "$tmp"
	else
		echo "manual_module_ownership_test: failure artifacts preserved in $tmp" >&2
	fi
	exit "$status"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

expect_manual_rejection()
{
	label=$1
	source=$2
	expected=$3
	if MEH_CACHE_DIR="$tmp/$label-cache" "$timeout" -k 5 90 "$compiler" check \
		--stdlib "$stdlib" "$source" >"$tmp/$label.log" 2>&1; then
		cat "$tmp/$label.log" >&2
		echo "manual_module_ownership_test: $label unexpectedly passed" >&2
		exit 1
	else
		rc=$?
	fi
	if [ "$rc" -eq 124 ] || [ "$rc" -eq 137 ] || [ "$rc" -eq 143 ]; then
		cat "$tmp/$label.log" >&2
		echo "manual_module_ownership_test: $label check timed out or was killed" >&2
		exit 1
	fi
	if ! grep -Fq "$expected" "$tmp/$label.log"; then
		cat "$tmp/$label.log" >&2
		echo "manual_module_ownership_test: $label missed the ownership diagnostic" >&2
		exit 1
	fi
}

expect_manual_rejection imported-bad "$fixtures/imported_bad/main.meh" \
	"owned value 'leaked' is not destroyed in manual function"
if [ "$(grep -c 'error:' "$tmp/imported-bad.log")" -ne 3 ] ||
	[ "$(grep -Fc "$fixtures/imported_bad/manual_api/manual_api.meh:" "$tmp/imported-bad.log")" -ne 3 ]; then
	cat "$tmp/imported-bad.log" >&2
	echo 'manual_module_ownership_test: imported manual diagnostics were not limited to the three module declarations' >&2
	exit 1
fi

expect_manual_rejection primary-bad "$fixtures/primary_bad/main.meh" \
	"owned value 'leakedManual' is not destroyed in manual function"
if [ "$(grep -c 'error:' "$tmp/primary-bad.log")" -ne 1 ]; then
	cat "$tmp/primary-bad.log" >&2
	echo 'manual_module_ownership_test: primary manual mode leaked into imported automatic modules or the prelude' >&2
	exit 1
fi

printf 'manual module ownership ok\n' > "$tmp/expected.stdout"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"
backends=llvm
case "$(uname -s):$(uname -m)" in
	Darwin:arm64|Darwin:aarch64) backends="$backends darwin-arm64" ;;
esac
for project in imported_good primary_good; do
	for backend in $backends; do
		label="$project-$backend"
		if MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/$label-cache" "$timeout" -k 5 90 "$compiler" build \
			"$fixtures/$project/main.meh" --stdlib "$stdlib" --runtime full \
			--static-runtime --static-stdlib --force -o "$tmp/$label" >"$tmp/$label.build.log" 2>&1; then :
		else
			cat "$tmp/$label.build.log" >&2
			echo "manual_module_ownership_test: $label build failed" >&2
			exit 1
		fi
		if MEH_LEAK=1 "$timeout" -k 5 10 "$tmp/$label" >"$tmp/$label.stdout" 2>"$tmp/$label.stderr"; then :
		else
			rc=$?
			cat "$tmp/$label.stdout" "$tmp/$label.stderr" >&2
			echo "manual_module_ownership_test: $label exited with status $rc" >&2
			exit 1
		fi
		if ! cmp "$tmp/expected.stdout" "$tmp/$label.stdout" || ! cmp "$tmp/expected.stderr" "$tmp/$label.stderr"; then
			diff -u "$tmp/expected.stdout" "$tmp/$label.stdout" >&2 || true
			diff -u "$tmp/expected.stderr" "$tmp/$label.stderr" >&2 || true
			echo "manual_module_ownership_test: $label output or leak report differs" >&2
			exit 1
		fi
	done
done

echo 'manual_module_ownership_test: module ownership pass'
