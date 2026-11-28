# TODO

See [compiler status](../meh-docs/compiler-status.md) for findings and the
[wish list](docs/wishlist.md) for longer-term ideas.

The six release build targets are macOS, Linux and FreeBSD on AMD64 and
ARM64.

## v0.81.0 Cortex-A76 acceptance

- Build and run the Cortex-A76 acceptance controls on Raspberry Pi BCM2712
  hardware.

## v0.81.0 Windows AMD64

- Add Win32 console input.
- Add Windows nonblocking reads for anonymous pipes.
- Extend Windows subprocess descriptor inheritance to nonstandard streams
  and implement the native process controls used by `os`.
- Resolve compiler directories, offline SDKs and sysroots from a Windows
  host. Enable the built-in Mach-O linker with an explicit macOS SDK.

### Later Windows work

- Support Win64 aggregate callbacks.
- Complete COFF COMDAT selection, weak-alias handling and SDK linker-directive
  support for foreign inputs.
- Extend Windows socket support with duplication and nonblocking I/O.
  Verify Unix-domain sockets.
- Initialise nonconstant globals in hosted DLLs outside the Windows loader lock.
- Add file watching, CPU sampling, a shared standard library and release
  packaging.

## v0.82.0 or later Cortex-A53 acceptance

- Add a Cortex-A53 profile for 64-bit Raspberry Pi Zero 2 W. Verify instruction
  and directive limits with the ARM64 corpus and run representative programmes
  on the board.

## WASI

- Remove the LLVM dependency by adding native WebAssembly code generation and
  WASI linking. Verify module validation and execution.
- Define WASI platform module overrides for `FileInfo`, `StatInfo`, `Cwd`
  and frame pointers. Exercise a standalone programme in the WASI runner.
