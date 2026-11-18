#!/bin/sh
set -eu

compiler=${1:?usage: coroutine_borrow_paths_test.sh COMPILER STDLIB}
stdlib=${2:?usage: coroutine_borrow_paths_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
timeout=$(command -v gtimeout || command -v timeout || true)
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] || {
	echo 'coroutine_borrow_paths_test: compiler, stdlib and timeout are required' >&2
	exit 1
}

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
. "$root/scripts/bench-lib.sh"
bench_require_root "$root"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-coroutine-borrow-paths.XXXXXX")
cleanup()
{
	rc=$?
	if [ "$rc" -eq 0 ]; then rm -rf "$tmp"; else echo "coroutine_borrow_paths_test: logs preserved in $tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

build_object()
{
	backend=$1
	source=$2
	output=$3
	log=$4
	MEH_BACKEND="${backend#darwin-arm64}" MEH_BACKEND_OBJECT_ONLY=1 MEH_CACHE_DIR="$tmp/cache-$backend-$(basename "$output")" \
		"$timeout" -k 5 90 "$compiler" build "$source" --stdlib "$stdlib" --static-runtime --static-stdlib --force -o "$output" > "$log" 2>&1
}

positive="$MEH_BENCH_ROOT/darwin-arm64/borrowed-record-coroutines.meh"
for backend in llvm darwin-arm64; do
	if ! build_object "$backend" "$positive" "$tmp/$backend-positive.o" "$tmp/$backend-positive.log"; then
		cat "$tmp/$backend-positive.log" >&2
		echo "coroutine_borrow_paths_test: $backend rejected coordinated content mutation" >&2
		exit 1
	fi
	for kind in field_replacement index_replacement borrow_return_replacement grouped_borrow_return_replacement; do
		source="$root/tests/toolchain/fixtures/coroutine_borrow_paths/$kind.meh"
		log="$tmp/$backend-$kind.log"
		output="$tmp/$backend-$kind.o"
		set +e
		build_object "$backend" "$source" "$output" "$log"
		rc=$?
		set -e
		case "$kind" in
			field_replacement)
				line=$(awk '/handle = co/ { active = 1 } active && /holder\.payload = new BorrowPathPayload/ { print NR; exit }' "$source")
				;;
			index_replacement)
				line=$(awk '/items\[0\] = new BorrowPathPayload/ { print NR; exit }' "$source")
				;;
			borrow_return_replacement|grouped_borrow_return_replacement)
				line=$(awk '/handle = co/ { active = 1 } active && /owner\.record = new BorrowPathRecord/ { print NR; exit }' "$source")
				;;
		esac
		if [ "$rc" -eq 0 ] || [ "$rc" -eq 124 ] || [ "$rc" -eq 137 ] || [ -e "$output" ] ||
			! grep -Fq "$source:$line:" "$log" || ! grep -Fq 'cannot mutate a value while it is borrowed' "$log"; then
			cat "$log" >&2
			echo "coroutine_borrow_paths_test: $backend did not reject $kind at line $line" >&2
			exit 1
		fi
	done
done

echo 'coroutine_borrow_paths_test: coordinated content writes pass; borrowed storage replacement is rejected'
