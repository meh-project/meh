# TODO

See [compiler status](../meh-docs/compiler-status.md) for findings and the
[wish list](docs/wishlist.md) for longer-term ideas.

The release build targets are macOS, Linux and FreeBSD on AMD64 and
ARM64, and Windows on AMD64.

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

## Runtime and stdlib split

- Move `stdlib/runtime/` to a top-level `runtime/` directory and remove any
  `runtime -> stdlib` import cycle (e.g. `io`) so dependencies are one-way.
- Add `--runtime` / `MEH_RUNTIME` discovery in `mehc` for prelude loading and
  runtime library builds, separate from `--stdlib`.
- Generate a signature-only runtime interface file so installed distributions
  can ship compiled static and dynamic `libmeh_runtime` libraries without
  `runtime/` source, while `stdlib/` ships source and `libmeh_std`.
- Update `./package`, installers, `scripts/uninstall-meh.sh`, and `genindex`
  for the separated paths and `libmeh_runtime` archive checks.

## Standard library additions

- Add structured `LDUR`, `LDURB`, `LDURSB`, `LDURH`, `LDURSH`, `LDURSW`,
  `STUR`, `STURB`, and `STURH` opcodes to `stdlib/asm/arm64` so callers can
  emit and inspect unscaled load/store instructions without raw words.
- Add a DWARF v4/v5 section emitter to `stdlib/object/dwarf` alongside the
  existing decoder.
