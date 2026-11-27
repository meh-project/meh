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

## v0.81.0 Windows AMD64

- Emit native PE/COFF objects, executables and DLLs. Implement relocations,
  imports and exports in Meh's own assembler and linker.
- Implement the Microsoft x64 ABI, including argument and result passing,
  register preservation, stack alignment, shadow space and structured
  exception unwinding.
- Port runtime threading, synchronisation and virtual memory to Windows.
  Integrate coroutine scheduling and stack management with those primitives.
- Implement native Windows filesystem, networking and process APIs in the
  standard library. Support Unicode paths and Windows-specific behaviour.
- Add Windows AMD64 cross-compilation from macOS and Linux, then bootstrap
  and self-host the compiler on Windows.
- Add release acceptance runners for native Windows and CrossOver. Exercise
  linked executables, DLL loading and calls, and runtime and standard-library
  fixtures in both environments.

## v0.82.0 or later Cortex-A53 acceptance

- Add a Cortex-A53 profile for 64-bit Raspberry Pi Zero 2 W. Verify instruction
  and directive limits with the ARM64 corpus and run representative programmes
  on the board.

## WASI

- Remove the LLVM dependency by adding native WebAssembly code generation and
  WASI linking. Verify module validation and execution.
- Define WASI platform module overrides for `FileInfo`, `StatInfo`, `Cwd`
  and frame pointers. Exercise a standalone programme in the WASI runner.
