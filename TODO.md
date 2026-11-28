# TODO

See [compiler status](../meh-docs/compiler-status.md) for findings and the
[wish list](docs/wishlist.md) for longer-term ideas.

The release build targets are macOS, Linux and FreeBSD on AMD64 and
ARM64, and Windows on AMD64.

## v0.81.0 Cortex-A76 acceptance

- Build and run the Cortex-A76 acceptance controls on Raspberry Pi BCM2712
  hardware.

## Windows AMD64

- Complete COFF COMDAT selection, weak-alias handling and SDK linker-directive
  support for foreign inputs.
- Read raw Windows `.res` files and merge independent resource trees at link time.
- Verify Windows Unix-domain sockets.
- Add Windows CPU sampling.

## v0.82.0 or later Cortex-A53 acceptance

- Add a Cortex-A53 profile for 64-bit Raspberry Pi Zero 2 W. Verify instruction
  and directive limits with the ARM64 corpus and run representative programmes
  on the board.

## WASI

- Remove the LLVM dependency by adding native WebAssembly code generation and
  WASI linking. Verify module validation and execution.
- Define WASI platform module overrides for `FileInfo`, `StatInfo`, `Cwd`
  and frame pointers. Exercise a standalone programme in the WASI runner.
