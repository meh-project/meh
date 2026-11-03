#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:-${MEH_STAGE1:-${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/build/standalone-v0/mehc}}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-reject-corpus.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "reject corpus: $*" >&2
	exit 1
}

[ -x "$compiler" ] || fail "stage1 compiler not found: $compiler"

if ! "$compiler" script-lib --help >/dev/null 2>&1 && [ "${MEH_REJECT_ALLOW_STAGE2_FALLBACK:-1}" != 0 ]; then
	MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
		MEH_CACHE_DIR="$tmp/bootstrap-cache" "$compiler" build "$root/mehc" \
			-o "$tmp/mehc" --force >"$tmp/bootstrap-output" 2>"$tmp/bootstrap-error" || {
			cat "$tmp/bootstrap-error" >&2
			fail "could not build stage2 compiler"
		}
	compiler="$tmp/mehc"
fi

count=0
for file in "$root"/tests/reject/*.meh; do
	count=$((count + 1))
	if "$compiler" check "$file" --stdlib "$root/stdlib" >"$tmp/output" 2>"$tmp/error"; then
		cat "$tmp/output" >&2
	cat "$tmp/error" >&2
		fail "accepted $file"
	fi
	if test ! -s "$tmp/error" && test ! -s "$tmp/output"; then
		fail "rejected $file without diagnostics"
	fi
	case "$file" in
	*/invalid_byte_list_element.meh)
		grep -Eq "cannot initialise 'data' as list:byte|list literal element does not fit (byte|uint8)" "$tmp/error" "$tmp/output" || {
			cat "$tmp/output" "$tmp/error" >&2
			fail "expected byte-list range diagnostic from $file"
		}
		;;
	*/direct_deinit.meh)
		matches=$(cat "$tmp/output" "$tmp/error" | grep -F -c 'deinit methods are called by the runtime and cannot be invoked directly' || true)
		[ "$matches" -eq 1 ] || fail "expected one direct deinit diagnostic from $file, got $matches"
		;;
	*/removed_pool_directive.meh)
		matches=$(cat "$tmp/output" "$tmp/error" | grep -F -c '@pool has been removed; use a lexical pool { ... } block' || true)
		[ "$matches" -eq 1 ] || fail "expected one @pool removal diagnostic from $file, got $matches"
		;;
	esac
done

[ "$count" -gt 0 ] || fail "no reject fixtures found"
echo "reject corpus: $count fixtures rejected"
