#!/bin/sh
set -eu

compiler=${1:?usage: borrowed_alias_scope_test.sh COMPILER STDLIB}
stdlib=${2:?usage: borrowed_alias_scope_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
timeout=$(command -v gtimeout || command -v timeout || true)
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] || {
	echo 'borrowed_alias_scope_test: compiler, stdlib and timeout are required' >&2
	exit 1
}
case "$(uname -s):$(uname -m)" in
	Darwin:arm64|Darwin:aarch64) backends='darwin-arm64 llvm' ;;
	*) backends=llvm ;;
esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
fixture="$root/tests/toolchain/fixtures/borrowed_alias_scope"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-borrowed-alias-scope.XXXXXX")
cleanup()
{
	status=$?
	trap - EXIT
	if [ "$status" -eq 0 ]; then
		rm -rf "$tmp"
	else
		echo "borrowed_alias_scope_test: evidence preserved in $tmp" >&2
	fi
	exit "$status"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
printf 'borrowed alias scope ok\n' > "$tmp/expected.stdout"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"

reject()
{
	backend=$1
	kind=$2
	needle=$3
	diagnostic=$4
	source="$fixture/$kind.meh"
	line=$(awk -v needle="$needle" 'index($0, needle) { print NR; exit }' "$source")
	log="$tmp/$backend-$kind.log"
	output="$tmp/$backend-$kind.o"
	set +e
	MEH_BACKEND="${backend#darwin-arm64}" MEH_BACKEND_OBJECT_ONLY=1 MEH_CACHE_DIR="$tmp/$backend-$kind-cache" \
		"$timeout" -k 5 90 "$compiler" build "$source" -o "$output" \
		--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --force > "$log" 2>&1
	rc=$?
	set -e
	if [ -z "$line" ] || [ "$rc" -eq 0 ] || [ "$rc" -eq 124 ] || [ "$rc" -eq 137 ] ||
		[ -e "$output" ] || ! grep -Fq "$source:$line:1: error:" "$log" ||
		! grep -Fq "$diagnostic" "$log"; then
		cat "$log" >&2
		echo "borrowed_alias_scope_test: $backend failed to reject $kind at line ${line:-unknown}" >&2
		exit 1
	fi
}

for backend in $backends; do
	if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/$backend-cache" \
		"$timeout" -k 5 120 "$compiler" build "$fixture/main.meh" -o "$tmp/$backend" \
		--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --force > "$tmp/$backend.build.log" 2>&1; then
		cat "$tmp/$backend.build.log" >&2
		echo "borrowed_alias_scope_test: $backend positive build failed" >&2
		exit 1
	fi
	set +e
	MEH_LEAK=1 "$timeout" -k 2 15 "$tmp/$backend" > "$tmp/$backend.stdout" 2> "$tmp/$backend.stderr"
	rc=$?
	set -e
	if [ "$rc" -ne 0 ] || ! cmp -s "$tmp/expected.stdout" "$tmp/$backend.stdout" ||
		! cmp -s "$tmp/expected.stderr" "$tmp/$backend.stderr"; then
		cat "$tmp/$backend.stdout" "$tmp/$backend.stderr" >&2
		echo "borrowed_alias_scope_test: $backend output or leak report differs (status $rc)" >&2
		exit 1
	fi
	reject "$backend" reject_replace 'owner = new BorrowedAliasScopeOwner(42)' 'cannot mutate a value while it is borrowed'
	reject "$backend" reject_free 'free(owner)' "cannot destroy 'owner' while it is borrowed"
	reject "$backend" reject_plain_nested_replace 'owner = new BorrowedAliasScopeOwner(42)' 'cannot mutate a value while it is borrowed'
	reject "$backend" reject_branch_first 'first = new BorrowedAliasScopeOwner(3)' 'cannot mutate a value while it is borrowed'
	reject "$backend" reject_branch_second 'second = new BorrowedAliasScopeOwner(4)' 'cannot mutate a value while it is borrowed'
	reject "$backend" reject_branch_same_owner 'owner = new BorrowedAliasScopeOwner(2)' 'cannot mutate a value while it is borrowed'
	reject "$backend" reject_copy_first 'first = new BorrowedAliasScopeOwner(3)' 'cannot mutate a value while it is borrowed'
	reject "$backend" reject_copy_second 'second = new BorrowedAliasScopeOwner(4)' 'cannot mutate a value while it is borrowed'
	reject "$backend" reject_task_first 'first = new BorrowedAliasScopeOwner(3)' 'cannot mutate a value while it is borrowed'
	reject "$backend" reject_task_second 'second = new BorrowedAliasScopeOwner(4)' 'cannot mutate a value while it is borrowed'
done

if [ "$backends" = 'darwin-arm64 llvm' ]; then
	cmp "$tmp/darwin-arm64.stdout" "$tmp/llvm.stdout"
	cmp "$tmp/darwin-arm64.stderr" "$tmp/llvm.stderr"
fi

echo 'borrowed_alias_scope_test: escaped aliases retain owner guards across implicit joins and plain blocks, then release them when cleared'
