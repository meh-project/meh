#!/bin/sh
set -eu
compiler=${1:?usage: coroutine_borrow_owner_test.sh COMPILER STDLIB}
stdlib=${2:?usage: coroutine_borrow_owner_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
timeout=$(command -v gtimeout || command -v timeout || true)
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] || {
	echo 'coroutine_borrow_owner_test: compiler, stdlib and timeout are required' >&2
	exit 1
}
case "$(uname -s):$(uname -m)" in
	Darwin:arm64|Darwin:aarch64) backends='darwin-arm64 llvm' ;;
	*) backends=llvm ;;
esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
fixture="$root/tests/toolchain/fixtures/coroutine_borrow_owner"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-coroutine-borrow-owner.XXXXXX")
cleanup()
{
	status=$?
	trap - EXIT
	if [ "$status" -eq 0 ]; then
		rm -rf "$tmp"
	else
		echo "coroutine_borrow_owner_test: failure artifacts preserved in $tmp" >&2
	fi
	exit "$status"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

reject_owner_change()
{
	backend=$1
	case_name=$2
	needle=$3
	diagnostic=$4
	source="$fixture/$case_name.meh"
	line=$(awk -v needle="$needle" 'index($0, needle) { line=NR } END { if (line) print line }' "$source")
	log="$tmp/$backend-$case_name.log"
	set +e
	MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/cache-$backend-$case_name" \
		"$timeout" -k 5 90 "$compiler" build "$source" -o "$tmp/$backend-$case_name" \
		--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --force > "$log" 2>&1
	rc=$?
	set -e
	if [ -z "$line" ] || [ "$rc" -eq 0 ] || [ "$rc" -eq 124 ] || [ "$rc" -eq 137 ] ||
		[ -e "$tmp/$backend-$case_name" ] ||
		! grep -Fq "$source:$line:1: error:" "$log" ||
		! grep -Fq "$diagnostic" "$log"; then
		cat "$log" >&2
		echo "coroutine_borrow_owner_test: $backend accepted or misdiagnosed $case_name at line ${line:-unknown}" >&2
		exit 1
	fi
}

build_and_run()
{
	backend=$1
	case_name=$2
	log="$tmp/$backend-$case_name.build.log"
	if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/cache-$backend-$case_name" \
		"$timeout" -k 5 90 "$compiler" build "$fixture/$case_name.meh" -o "$tmp/$backend-$case_name" \
		--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --force > "$log" 2>&1; then
		cat "$log" >&2
		echo "coroutine_borrow_owner_test: $backend rejected safe $case_name control" >&2
		exit 1
	fi
	if ! "$timeout" -k 2 10 "$tmp/$backend-$case_name" > "$tmp/$backend-$case_name.stdout" 2> "$tmp/$backend-$case_name.stderr"; then
		cat "$tmp/$backend-$case_name.stdout" "$tmp/$backend-$case_name.stderr" >&2
		echo "coroutine_borrow_owner_test: $backend safe $case_name control failed at runtime" >&2
		exit 1
	fi
	[ ! -s "$tmp/$backend-$case_name.stdout" ] && [ ! -s "$tmp/$backend-$case_name.stderr" ] || {
		cat "$tmp/$backend-$case_name.stdout" "$tmp/$backend-$case_name.stderr" >&2
		echo "coroutine_borrow_owner_test: $backend safe $case_name control changed output" >&2
		exit 1
	}
}

build_and_run_fresh_cleanup()
{
	backend=$1
	case_name=fresh_borrowed_cleanup
	log="$tmp/$backend-$case_name.build.log"
	if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/cache-$backend-$case_name" \
		"$timeout" -k 5 90 "$compiler" build "$fixture/$case_name.meh" -o "$tmp/$backend-$case_name" \
		--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --force > "$log" 2>&1; then
		cat "$log" >&2
		echo "coroutine_borrow_owner_test: $backend rejected $case_name control" >&2
		exit 1
	fi
	if ! MEH_LEAK=1 "$timeout" -k 2 10 "$tmp/$backend-$case_name" > "$tmp/$backend-$case_name.stdout" 2> "$tmp/$backend-$case_name.stderr"; then
		cat "$tmp/$backend-$case_name.stdout" "$tmp/$backend-$case_name.stderr" >&2
		echo "coroutine_borrow_owner_test: $backend $case_name failed at runtime" >&2
		exit 1
	fi
	printf 'fresh borrowed coroutine cleanup ok\n' > "$tmp/$case_name.expected.stdout"
	printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/$case_name.expected.stderr"
	cmp "$tmp/$case_name.expected.stdout" "$tmp/$backend-$case_name.stdout" || {
		cat "$tmp/$backend-$case_name.stdout" >&2
		echo "coroutine_borrow_owner_test: $backend $case_name stdout differs" >&2
		exit 1
	}
	cmp "$tmp/$case_name.expected.stderr" "$tmp/$backend-$case_name.stderr" || {
		cat "$tmp/$backend-$case_name.stderr" >&2
		echo "coroutine_borrow_owner_test: $backend $case_name leak report differs" >&2
		exit 1
	}
}

for backend in $backends; do
	reject_owner_change "$backend" deferred_alias_wait 'defer { wait(handle) }' "coroutine handle 'handle' has already been completed"
	reject_owner_change "$backend" replace 'owner = new CoroutineBorrowOwnerItem(99)' "cannot mutate a value while it is borrowed"
	reject_owner_change "$backend" free 'free(owner)' "cannot destroy 'owner' while it is borrowed"
	reject_owner_change "$backend" take 'coroutineBorrowOwnerConsume(owner)' "cannot consume 'owner' while it is borrowed"
	reject_owner_change "$backend" cancel_replace 'owner = new CoroutineBorrowOwnerItem(99)' "cannot mutate a value while it is borrowed"
	reject_owner_change "$backend" alias_replace 'owner = new CoroutineBorrowOwnerItem(99)' "cannot mutate a value while it is borrowed"
	reject_owner_change "$backend" grouped_replace 'owner = new CoroutineBorrowOwnerItem(99)' "cannot mutate a value while it is borrowed"
	reject_owner_change "$backend" grouped_detach 'detach(task)' "borrowed value cannot escape through detached coroutine"
	reject_owner_change "$backend" method_free 'free(owner)' "cannot destroy 'owner' while it is borrowed"
	reject_owner_change "$backend" method_replace 'owner = new CoroutineBorrowMethodOwner(99)' "cannot mutate a value while it is borrowed"
	reject_owner_change "$backend" method_local_replace 'owner = new CoroutineBorrowMethodOwner(99)' "cannot mutate a value while it is borrowed"
	reject_owner_change "$backend" field_replace 'owner = new CoroutineBorrowFieldOwner' "cannot mutate a value while it is borrowed"
	reject_owner_change "$backend" field_free 'free(owner)' "cannot destroy 'owner' while it is borrowed"
	reject_owner_change "$backend" index_replace 'items = [new CoroutineBorrowIndexItem(99)]' "cannot mutate a value while it is borrowed"
	reject_owner_change "$backend" index_free 'free(items)' "cannot destroy 'items' while it is borrowed"
	for case_name in alias_wait cancel_wait implicit_join method_wait_replace method_implicit_alias_join field_wait_replace index_wait_replace; do
		build_and_run "$backend" "$case_name"
	done
	build_and_run_fresh_cleanup "$backend"
done
echo 'coroutine_borrow_owner_test: owner protection, field/index roots, task aliases, join controls and fresh borrowed cleanup pass'
