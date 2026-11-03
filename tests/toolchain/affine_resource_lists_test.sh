#!/bin/sh
set -eu

compiler=${1:?usage: affine_resource_lists_test.sh COMPILER STDLIB}
stdlib=${2:?usage: affine_resource_lists_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
timeout=$(command -v gtimeout || command -v timeout || true)
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] || {
	echo 'affine_resource_lists_test: compiler, stdlib and timeout are required' >&2
	exit 1
}

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
. "$root/scripts/bench-lib.sh"
bench_require_root "$root"
positive="$MEH_BENCH_ROOT/darwin-arm64/affine_resource_lists.meh"
borrowedCalls="$root/tests/toolchain/affine_list_borrowed_calls.meh"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-affine-resource-lists.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM

if ! MEH_CACHE_DIR="$tmp/cache" "$timeout" -k 5 90 "$compiler" check \
	"$positive" --stdlib "$stdlib" > "$tmp/check.log" 2>&1; then
	cat "$tmp/check.log" >&2
	echo 'affine_resource_lists_test: moved-buffer list fixture failed analysis' >&2
	exit 1
fi

if ! MEH_CACHE_DIR="$tmp/cache" "$timeout" -k 5 30 "$compiler" check \
	"$borrowedCalls" --stdlib "$stdlib" > "$tmp/borrowed-calls.log" 2>&1; then
	cat "$tmp/borrowed-calls.log" >&2
	echo 'affine_resource_lists_test: borrowed function arguments failed analysis' >&2
	exit 1
fi

if ! MEH_CACHE_DIR="$tmp/cache" "$timeout" -k 5 120 "$compiler" build \
	"$positive" --stdlib "$stdlib" --runtime full --static-runtime \
	--static-stdlib --sanitize=address --force -o "$tmp/positive" \
	> "$tmp/build.log" 2>&1; then
	cat "$tmp/build.log" >&2
	echo 'affine_resource_lists_test: moved-buffer list fixture failed to build' >&2
	exit 1
fi

printf 'affine resource lists ok\n' > "$tmp/expected.stdout"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"
if MEH_LEAK=1 "$timeout" -k 2 15 "$tmp/positive" \
	> "$tmp/positive.stdout" 2> "$tmp/positive.stderr"; then :
	else
	rc=$?
	cat "$tmp/positive.stdout" "$tmp/positive.stderr" >&2
	echo "affine_resource_lists_test: positive fixture exited $rc" >&2
	exit 1
fi
if ! cmp -s "$tmp/expected.stdout" "$tmp/positive.stdout" || \
	! cmp -s "$tmp/expected.stderr" "$tmp/positive.stderr"; then
	cat "$tmp/positive.stdout" "$tmp/positive.stderr" >&2
	echo 'affine_resource_lists_test: positive fixture output or leak report differed' >&2
	exit 1
fi

for fixture in affine_map_index_free affine_list_slot_replace affine_list_slice affine_list_index_copy affine_list_index_free \
	affine_list_literal_copy affine_list_append_copy affine_list_loop_copy \
	affine_list_loop_free affine_list_assign_copy affine_list_return \
	affine_list_call_owner affine_buffer_group_copy affine_list_constructor_copy \
	affine_list_constructor_later_copy affine_list_constructor_slot_copy affine_list_group_literal_copy; do
	log="$tmp/$fixture.log"
	if MEH_CACHE_DIR="$tmp/cache" "$timeout" -k 5 30 "$compiler" check \
		"$root/tests/reject/$fixture.meh" --stdlib "$stdlib" > "$log" 2>&1; then
		cat "$log" >&2
		echo "affine_resource_lists_test: accepted $fixture" >&2
		exit 1
	fi
	case "$fixture" in
		affine_map_index_free) expected="cannot transfer borrowed value 'storedBuffer'" ;;
		affine_list_slot_replace) expected='cannot assign to an affine list element because the source slot cannot be cleared' ;;
		affine_list_slice) expected='cannot slice a list containing affine resources' ;;
		affine_list_index_free) expected='cannot free an affine resource borrowed from a list' ;;
		affine_list_index_copy) expected='affine resource cannot be copied; use move() to transfer it' ;;
		affine_list_loop_copy) expected='affine resource cannot be copied; use move() to transfer it' ;;
		affine_list_loop_free) expected="cannot transfer borrowed value 'value'" ;;
		affine_list_return) expected='cannot return an affine resource borrowed from a list' ;;
		affine_list_assign_copy) expected='affine resource cannot be copied; use move() to transfer it' ;;
		affine_buffer_group_copy) expected='affine resource cannot be copied; use move() to transfer it' ;;
		affine_list_call_owner) expected='cannot pass an affine resource borrowed from a list to an owning parameter' ;;
		*) expected='affine resource cannot be copied into a list' ;;
	esac
	if ! grep -Fq "$expected" "$log"; then
		cat "$log" >&2
		echo "affine_resource_lists_test: $fixture failed without its expected diagnostic" >&2
		exit 1
	fi
done

echo 'affine_resource_lists_test: moved resources remain usable in lists; copying, slicing and freeing borrowed elements are rejected'
