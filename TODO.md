# TODO

See [compiler status](../meh-docs/compiler-status.md) for findings and the
[wish list](docs/wishlist.md) for longer-term ideas.

The release build targets are macOS, Linux and FreeBSD on AMD64 and
ARM64, and Windows on AMD64.

## Language and runtime

- **Self-hosting adoption (`v0.93.1`+):** Adopt `v0.93.0` language and stdlib
  features (`make([]T, len, cap)`, `strView`, `borrow(self)`, bulk raw
  intrinsics, and scoped `stdlib/mem` arenas) in hot `mehc/` paths now that
  `meh-bootstrap` v9 (`v0.93.0`) is pinned.
- **Constrained 2 GB host builds:** Reduce peak live AST, typecheck, and
  lowering memory in `mehc` so cold self-hosted builds fit comfortably within
  2 GB RAM under `--memory=arc`.

## Native AMD64

- Complete remaining general aggregate and callable ABI combinations in
  `mehc/amd64/`.

## Windows AMD64

- Implement and enable Windows Unix-domain sockets.
- Wire CPU sampling to native Windows thread CPU counters.

## v0.N.0 or later Cortex-A53 acceptance

- Add a Cortex-A53 profile for 64-bit Raspberry Pi Zero 2 W.

## WASI

- Remove the LLVM dependency by adding native WebAssembly code generation and
  WASI linking.
- Define WASI platform module overrides for `FileInfo`, `StatInfo`, `Cwd`
  and frame pointers.

## Script embedding C API

- Add a session-based C embedding API in `mehscript.h` / `mehscript.c`
  (`meh_script_new` / `eval` / `free`) with selectable host capability modules
  (`core`, `sys`, `net`, `data`).
