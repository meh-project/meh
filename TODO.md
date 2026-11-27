# TODO

See [compiler status](../meh-docs/compiler-status.md) for findings and the
[wish list](docs/wishlist.md) for longer-term ideas.

The six release build targets are macOS, Linux and FreeBSD on AMD64 and
ARM64.

## v0.81.0 Cortex-A76 acceptance

- Apply the v0.80.0 ARM64 acceptance criteria with `--cpu=cortex-a76`. Verify
  instruction and directive feature limits against reference tools and build and
  run on Raspberry Pi BCM2712 hardware.
- Extend `.prefalign` to functions sharing an ELF code section. Cover the
  Advanced SIMD widening, permutation and interleaved loads emitted by the
  auto-vectorised Ennui network shim.

## v0.82.0 or later Cortex-A53 acceptance

- Add a Cortex-A53 profile for 64-bit Raspberry Pi Zero 2 W. Verify instruction
  and directive limits with the ARM64 corpus and run representative programmes
  on the board.

## WASI

- Remove the LLVM dependency by adding native WebAssembly code generation and
  WASI linking. Verify module validation and execution.
- Define WASI platform module overrides for `FileInfo`, `StatInfo`, `Cwd`
  and frame pointers. Exercise a standalone programme in the WASI runner.
