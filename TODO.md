# TODO

See [compiler status](../meh-docs/compiler-status.md) for findings and the
[wish list](docs/wishlist.md) for longer-term ideas.

The release build targets are macOS, Linux and FreeBSD on AMD64 and
ARM64, and Windows on AMD64.

## Incremental native builds

- Persist capture layouts, indirect-call targets, interface tables and coroutine
  cleanup registrations so their unchanged function bodies can skip lowering.
- Persist method receiver bindings, generic instantiations, inferred borrows
  and ownership transfers so bodies that depend on them can skip type checking
  after an unrelated file edit.

## Windows AMD64

- Verify Windows Unix-domain sockets.
- Verify CPU sampling against native Windows thread CPU counters.

## v0.N.0 or later Cortex-A53 acceptance

- Add a Cortex-A53 profile for 64-bit Raspberry Pi Zero 2 W. Verify instruction
  and directive limits with the ARM64 corpus and run representative programmes
  on the board.

## WASI

- Remove the LLVM dependency by adding native WebAssembly code generation and
  WASI linking. Verify module validation and execution.
- Define WASI platform module overrides for `FileInfo`, `StatInfo`, `Cwd`
  and frame pointers. Exercise a standalone programme in the WASI runner.

## Future toolchain extensions

- Add a machine-code disassembler to the toolchain.

## Composite type (`TK.Tuple`) cross-pass completeness

- Complete `TK.Tuple` and nested composite type (`tuple:[...]`, `fn:...`)
  handling across semantic analysis, generic instantiation, ownership/borrowing,
  LLVM IR generation, and native machine backends (including layout/alignment,
  copy/retain/release, ABI/C-interop boundaries, and container element storage).
