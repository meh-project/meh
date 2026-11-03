#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd)
mehc=${MEH_STAGE1:-${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/build/standalone-v0/mehc}
tmpd=$(mktemp -d)
trap 'rm -rf "$tmpd"' EXIT

llvm_mc=${LLVM_MC:-$(command -v llvm-mc || echo /opt/homebrew/opt/llvm/bin/llvm-mc)}
if ! "$llvm_mc" -triple=wasm32 -filetype=obj \
	"$root/stdlib/runtime/asm/wasm_alloc_wasm32.s" \
	-o "$tmpd/wasm_alloc.o"; then
	echo "WASM allocator assembly did not assemble" >&2
	exit 1
fi
if ! llvm-nm "$tmpd/wasm_alloc.o" 2>/dev/null | grep -q ' T meh_wasm_malloc$' || \
	! llvm-nm "$tmpd/wasm_alloc.o" 2>/dev/null | grep -q ' T meh_wasm_free$'; then
	echo "WASM allocator object is missing its ABI symbols" >&2
	exit 1
fi
if ! "$llvm_mc" -triple=wasm32 -filetype=obj \
	"$root/stdlib/runtime/asm/wasm_wasi.s" \
	-o "$tmpd/wasm_wasi.o"; then
	echo "WASM WASI assembly did not assemble" >&2
	exit 1
fi
for symbol in meh_wasi_read meh_wasi_write meh_wasi_close
do
	if ! llvm-nm "$tmpd/wasm_wasi.o" 2>/dev/null | grep -q " T $symbol$"; then
		echo "WASM WASI object is missing $symbol" >&2
		exit 1
	fi
done
for symbol in fd_read fd_write fd_close
do
	if ! llvm-nm "$tmpd/wasm_wasi.o" 2>/dev/null | grep -q " U $symbol$"; then
		echo "WASM WASI object is missing direct import $symbol" >&2
		exit 1
	fi
done
if llvm-nm "$tmpd/wasm_wasi.o" 2>/dev/null | grep -Eq ' U (read|write|close)$'; then
	echo "WASM WASI object depends on a libc stdio wrapper" >&2
	exit 1
fi
obj2yaml=$(command -v obj2yaml || true)
if [ -n "$obj2yaml" ]; then
	if ! "$obj2yaml" "$tmpd/wasm_wasi.o" >"$tmpd/wasm_wasi.yaml"; then
		echo "could not inspect WASM WASI object" >&2
		exit 1
	fi
	for import in fd_read fd_write fd_close
	do
		if ! grep -A2 -E "Module: +wasi_snapshot_preview1$" "$tmpd/wasm_wasi.yaml" | grep -q "Field: *$import$"; then
			echo "WASM WASI object has incorrect import module/name for $import" >&2
			exit 1
		fi
	done
fi

MEH_CACHE_DIR="$tmpd/cache"  \
	MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
	"$mehc" emit-ir "$root/examples/basics/strings.meh" \
		-T wasm32-wasi --profile-symbols -o "$tmpd/strings.ll" --force >/dev/null

if grep -Eq 'call .*@(strlen|meh_syscall6)\(' "$tmpd/strings.ll"; then
	echo "wasm IR unexpectedly depends on a host strlen/syscall" >&2
	exit 1
fi
if ! grep -q '@const.str.data' "$tmpd/strings.ll"; then
	echo "wasm IR did not emit static string data" >&2
	exit 1
fi

echo "wasm IR: ok"
