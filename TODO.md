# TODO

See [compiler status](../meh-docs/compiler-status.md) for findings and the
[wish list](docs/wishlist.md) for longer-term ideas.

The six release build targets are macOS, Linux and FreeBSD on AMD64 and
ARM64.

## v0.81.0 Cortex-A76 acceptance

- Build and run the Cortex-A76 acceptance controls on Raspberry Pi BCM2712
  hardware.

## v0.81.0 Windows AMD64

- Extend Win64 ABI lowering to aggregate calls, aggregate results and callbacks.
- Complete COFF COMDAT selection, weak-alias handling and SDK linker-directive
  support for foreign inputs.
- Port runtime threading, synchronisation and virtual memory to Windows.
  Integrate coroutine scheduling and stack management with those primitives.
- Implement native Windows filesystem, networking and process APIs in the
  standard library. Support Unicode paths and Windows-specific behaviour.
- Cross-build an embedded-runtime Windows compiler and add a PowerShell
  bootstrap for rebuilding it under Windows.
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
