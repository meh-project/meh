#!/bin/sh
set -eu
compiler=${1:?usage: coroutine_borrow_detach_test.sh COMPILER STDLIB}
stdlib=${2:?usage: coroutine_borrow_detach_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
timeout=$(command -v gtimeout || command -v timeout || true)
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] || {
	echo 'coroutine_borrow_detach_test: compiler, stdlib and timeout are required' >&2
	exit 1
}
case "$(uname -s):$(uname -m)" in
	Darwin:arm64|Darwin:aarch64) backends='darwin-arm64 llvm' ;;
	*) backends=llvm ;;
esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
fixture="$root/tests/toolchain/fixtures/coroutine_borrow_detach"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-coroutine-borrow-detach.XXXXXX")
cleanup()
{
	status=$?
	trap - EXIT
	if [ "$status" -eq 0 ]; then
		rm -rf "$tmp"
	else
		echo "coroutine_borrow_detach_test: failure artifacts preserved in $tmp" >&2
	fi
	exit "$status"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

reject_borrowed_detach()
{
	backend=$1
	case_name=$2
	source="$fixture/$case_name.meh"
	line=$(awk '/detach\(task\)/ { print NR; exit }' "$source")
	log="$tmp/$backend-$case_name.log"
	set +e
	MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/cache-$backend-$case_name" \
		"$timeout" -k 5 90 "$compiler" build "$source" -o "$tmp/$backend-$case_name" \
		--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --force > "$log" 2>&1
	rc=$?
	set -e
	if [ "$rc" -eq 0 ] || [ "$rc" -eq 124 ] || [ "$rc" -eq 137 ] ||
		[ -e "$tmp/$backend-$case_name" ] ||
		! grep -Fq "$source:$line:" "$log" ||
		! grep -Fq 'borrowed value cannot escape through detached coroutine' "$log"; then
		cat "$log" >&2
		echo "coroutine_borrow_detach_test: $backend accepted or misdiagnosed $case_name" >&2
		exit 1
	fi
}

reject_pooled_detach()
{
	backend=$1
	case_name=$2
	if [ "$case_name" = pooled_capture ]; then
		source="$root/tests/reject/detached_pooled_capture.meh"
	else
		source="$fixture/$case_name.meh"
	fi
	line=$(awk '/detach\(task\)/ { print NR; exit }' "$source")
	log="$tmp/$backend-$case_name.log"
	set +e
	MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/cache-$backend-$case_name" \
		"$timeout" -k 5 90 "$compiler" build "$source" -o "$tmp/$backend-$case_name" \
		--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --force > "$log" 2>&1
	rc=$?
	set -e
	if [ "$rc" -eq 0 ] || [ "$rc" -eq 124 ] || [ "$rc" -eq 137 ] ||
		[ -e "$tmp/$backend-$case_name" ] ||
		! grep -Fq "$source:$line:1: error:" "$log" ||
		! grep -Fq 'pooled value cannot escape through detached coroutine' "$log"; then
		cat "$log" >&2
		echo "coroutine_borrow_detach_test: $backend accepted or misdiagnosed $case_name detach" >&2
		exit 1
	fi
}

for backend in $backends; do
	reject_pooled_detach "$backend" pooled_capture
	reject_pooled_detach "$backend" pooled_index
	reject_pooled_detach "$backend" pooled_colon_lookup
	reject_pooled_detach "$backend" pooled_group
	reject_pooled_detach "$backend" pooled_slice
	reject_pooled_detach "$backend" pooled_method_result
	reject_borrowed_detach "$backend" direct
	reject_borrowed_detach "$backend" fnvalue
	reject_borrowed_detach "$backend" method_result
	reject_borrowed_detach "$backend" field
	reject_borrowed_detach "$backend" index
	for case_name in take joined joined_shared; do
		if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/cache-$backend-$case_name" \
			"$timeout" -k 5 90 "$compiler" build "$fixture/$case_name.meh" -o "$tmp/$backend-$case_name" \
			--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --force \
			> "$tmp/$backend-$case_name.build.log" 2>&1; then
			cat "$tmp/$backend-$case_name.build.log" >&2
			echo "coroutine_borrow_detach_test: $backend rejected safe $case_name control" >&2
			exit 1
		fi
		done
	if ! "$timeout" -k 2 10 "$tmp/$backend-joined" > "$tmp/$backend-joined.stdout" 2> "$tmp/$backend-joined.stderr"; then
		cat "$tmp/$backend-joined.stdout" "$tmp/$backend-joined.stderr" >&2
		echo "coroutine_borrow_detach_test: $backend joined-borrow control failed at runtime" >&2
		exit 1
	fi
	[ ! -s "$tmp/$backend-joined.stdout" ] && [ ! -s "$tmp/$backend-joined.stderr" ] || {
		cat "$tmp/$backend-joined.stdout" "$tmp/$backend-joined.stderr" >&2
		echo "coroutine_borrow_detach_test: $backend joined-borrow control changed output" >&2
		exit 1
	}
	if ! MEH_LEAK=1 "$timeout" -k 2 10 "$tmp/$backend-joined_shared" > "$tmp/$backend-shared.stdout" 2> "$tmp/$backend-shared.stderr"; then
		cat "$tmp/$backend-shared.stdout" "$tmp/$backend-shared.stderr" >&2
		exit 1
	fi
	printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/shared.expected.stderr"
	[ ! -s "$tmp/$backend-shared.stdout" ] && cmp "$tmp/shared.expected.stderr" "$tmp/$backend-shared.stderr" || {
		cat "$tmp/$backend-shared.stdout" "$tmp/$backend-shared.stderr" >&2
		exit 1
	}
	reject_borrowed_detach "$backend" method
done
echo 'coroutine_borrow_detach_test: explicit borrow detach rejection and safe controls pass'
