# TODO

See [compiler status](../meh-docs/compiler-status.md) for findings and the
[wish list](docs/wishlist.md) for longer-term ideas.

The six release build targets are macOS, Linux and FreeBSD on AMD64 and
ARM64.

## v0.81.0 Cortex-A76 acceptance

- Build and run the Cortex-A76 acceptance controls on Raspberry Pi BCM2712
  hardware.

## v0.81.0 Windows AMD64

- Add Win32 virtual memory, time, console, threading and synchronisation
  providers. Implement worker-owned fibres and preserve coroutine teardown.
- Add Unicode filesystem metadata, file locking, atomic publication and
  descriptor operations. Add process creation with explicit handle
  inheritance and concurrent output capture.
- Link hosted Windows executables with embedded providers. Initialise UTF-8
  arguments and environment before entering the scheduler or application.
- Resolve compiler directories, offline SDKs and sysroots from a Windows
  host. Enable the built-in Mach-O linker with an explicit macOS SDK.
- Cross-build a Windows AMD64 compiler from an existing Meh compiler so
  that Windows users can rebuild the current compiler with the PowerShell
  bootstrap.

### Later Windows work

- Extend Win64 ABI lowering to aggregate calls and results.
- Complete COFF COMDAT selection, weak-alias handling and SDK linker-directive
  support for foreign inputs.
- Add networking, file watching, shared providers and release packaging.

## v0.82.0 or later Cortex-A53 acceptance

- Add a Cortex-A53 profile for 64-bit Raspberry Pi Zero 2 W. Verify instruction
  and directive limits with the ARM64 corpus and run representative programmes
  on the board.

## WASI

- Remove the LLVM dependency by adding native WebAssembly code generation and
  WASI linking. Verify module validation and execution.
- Define WASI platform module overrides for `FileInfo`, `StatInfo`, `Cwd`
  and frame pointers. Exercise a standalone programme in the WASI runner.
