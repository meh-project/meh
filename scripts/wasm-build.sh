#!/bin/sh
# Builds a Meh program to a wasm32-wasi module and optionally runs it under
# node's WASI. This is the host-side proof for the WASM playground (roadmap
# item 24). Straight-line programs use the Meh runtime modules and a small
# WASI allocator boundary; coroutine and other native-only features remain an
# explicit unsupported capability. The mehc `main` entry symbol must be
# exported by the linker for the program to run.
#
# Requirements:
#   - a mehc binary (mehc/mehc) and an llc from the LLVM toolchain
#   - Clang, wasm-ld and an explicit WASI_SYSROOT containing wasi-libc
#   - node >= 20 (node:wasi preview1)
#
# Usage:
#   scripts/wasm-build.sh <prog.meh>           # build to /tmp/meh-wasm/<prog>.wasm
#   scripts/wasm-build.sh <prog.meh> --run     # build and run under node
set -eu

MEHC="${MEHC:-mehc/mehc}"
OUT_DIR="${OUT_DIR:-/tmp/meh-wasm}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
: "${WASI_SYSROOT:?set WASI_SYSROOT to a WASI SDK sysroot}"
[ -d "$WASI_SYSROOT/lib" ] || { echo "error: WASI_SYSROOT lacks target libraries" >&2; exit 1; }
LLC=$(sh "$ROOT/scripts/llvm-tool.sh" llc "" wasm32-wasi)
CLANG=$(sh "$ROOT/scripts/llvm-tool.sh" clang "${CC:-}" wasm32-wasi)
LLD=$(sh "$ROOT/scripts/llvm-tool.sh" wasm-ld "" wasm32-wasi)
builtins=$("$CLANG" --target=wasm32-wasi --sysroot="$WASI_SYSROOT" -print-libgcc-file-name)
[ -f "$builtins" ] || { echo "error: missing wasm32-wasi compiler-rt library '$builtins'; select LLVM with WASI compiler-rt using MEH_LLVM_PREFIX/CC and set WASI_SYSROOT" >&2; exit 1; }

[ $# -ge 1 ] || { echo "usage: $0 <prog.meh> [--run]" >&2; exit 1; }
SRC="$1"
RUN=0
[ "${2:-}" = "--run" ] && RUN=1
[ -f "$SRC" ] || { echo "error: no such source: $SRC" >&2; exit 1; }

STEM="$(basename "$SRC" .meh)"
mkdir -p "$OUT_DIR"

# Straight-line WASI programs use the Meh runtime policy. Keep only the
# allocator and direct WASI syscall bridges; the native C++ runtime owns
# threads, signals, mmap and context switching and must not be linked into a
# browser/WASI module.
"$CLANG" --target=wasm32-wasi -c \
	"$ROOT/stdlib/runtime/asm/wasm_alloc_wasm32.s" -o "$OUT_DIR/wasm_alloc.o"
"$CLANG" --target=wasm32-wasi -c \
	"$ROOT/stdlib/runtime/asm/wasm_wasi.s" -o "$OUT_DIR/wasm_wasi.o"

# The program: mehc emits LLVM IR text, llc lowers it to a wasm object.
"$MEHC" emit-ir "$SRC" --stdlib "$ROOT/stdlib" --target=wasm32-unknown-wasi --sysroot="$WASI_SYSROOT" -o "$OUT_DIR/$STEM.ll" --force >/dev/null
"$LLC" -filetype=obj --mtriple=wasm32-wasi "$OUT_DIR/$STEM.ll" -o "$OUT_DIR/$STEM.o"

# Link against wasi-libc for the small stdio bridge; export main so crt1's _start can reach it.
# (mehc emits main, but crt1 references it weakly, so without --export=main the
# linker drops it.)
"$CLANG" --target=wasm32-wasi --sysroot="$WASI_SYSROOT" -fuse-ld="$LLD" "$OUT_DIR/$STEM.o" "$OUT_DIR/wasm_alloc.o" "$OUT_DIR/wasm_wasi.o" \
	-o "$OUT_DIR/$STEM.wasm" -O2 -Wl,--export=main

echo "built $OUT_DIR/$STEM.wasm"
if [ "$RUN" -eq 1 ]; then
	node -e "
const { WASI } = require('node:wasi');
const fs = require('node:fs');
(async () => {
	const wasi = new WASI({ version: 'preview1' });
	const mod = await WebAssembly.compile(fs.readFileSync('$OUT_DIR/$STEM.wasm'));
	const inst = await WebAssembly.instantiate(mod, wasi.getImportObject());
	wasi.start(inst);
})();
"
fi
