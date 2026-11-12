#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${MEH_COMPILER:-$root/mehc/mehc}
tmpd=$(mktemp -d "${TMPDIR:-/tmp}/meh-basic-runtime.XXXXXX")
trap 'rm -rf "$tmpd"' EXIT HUP INT TERM

fail()
{
	echo "basic runtime: $*" >&2
	exit 1
}

find_tool()
{
	for candidate in "$(command -v llvm-nm 2>/dev/null || true)" /opt/homebrew/opt/llvm/bin/llvm-nm /opt/homebrew/opt/llvm@23/bin/llvm-nm
	do
		if [ -x "$candidate" ]; then echo "$candidate"; return 0; fi
	done
	fail "llvm-nm not found"
}

llvm_nm=$(find_tool)
fixture="$root/tests/toolchain/fixtures/freestanding/basic_aggregates.meh"
linker_script="$root/tests/toolchain/fixtures/freestanding/kernel.ld"

MEH_CACHE_DIR="$tmpd/cache" "$compiler" emit-ir "$fixture" --stdlib "$root/stdlib" \
	--freestanding -T none/arm64 --runtime basic --linker-script "$linker_script" \
	-o "$tmpd/basic.ll" --force >/dev/null || fail "could not emit basic runtime IR"
if grep -q 'runtimeRawAlloc\|__meh_heap_' "$tmpd/basic.ll"; then
	fail "basic aggregate IR depends on the heap"
fi

MEH_CACHE_DIR="$tmpd/build-cache" "$compiler" build "$fixture" --stdlib "$root/stdlib" \
	--freestanding -T none/arm64 --runtime basic --linker-script "$linker_script" \
	-o "$tmpd/basic" --force >/dev/null || fail "could not link basic runtime fixture"
[ -z "$("$llvm_nm" --undefined-only "$tmpd/basic.elf")" ] || fail "basic runtime ELF has undefined symbols"

echo "basic runtime: ok"
