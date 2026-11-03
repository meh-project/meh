#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:-${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/build/standalone-v0/mehc}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-stage1-size-opt.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "stage1_size_opt: $*" >&2
	exit 1
}

[ -x "$compiler" ] || fail "stage1 compiler not found: $compiler"

emit()
{
	level=$1
	output=$2
	MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
		MEH_CACHE_DIR="$tmp/cache-$level" "$compiler" emit-ir \
		--stdlib "$root/stdlib" "$root/examples/basics/strings.meh" "-$level" -o "$output" --force \
		>/dev/null || fail "could not emit -$level IR"
}

emit Os "$tmp/size.ll"
grep -Eq '^attributes #[0-9]+ = \{[^}]*optsize' "$tmp/size.ll" \
	|| fail "-Os IR is missing the optsize function attribute"

emit O2 "$tmp/speed.ll"
if grep -Eq '^attributes #[0-9]+ = \{[^}]*optsize' "$tmp/speed.ll"; then
	fail "-O2 IR unexpectedly has the optsize function attribute"
fi

echo "stage1 size optimisation: ok"
