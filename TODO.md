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

## Script embedding C API

- Add a session-based C embedding API in `mehscript.h` / `mehscript.c`
  (`meh_script_new` / `eval` / `free`) with selectable host capability modules
  (`core`, `sys`, `net`, `data`).

## Compiler concurrency

- Isolate mutable globals in `mehc/`, `stdlib/check/`, and `stdlib/syntax/`
  into per-build contexts so `arm64_parallel_functions`,
  `amd64_parallel_prepare`, `optional_providers`, and `build_mehk` can migrate
  from `fork()` workers to coroutines, and switch `mehc` signal cleanup from
  `os.WatchSignal` to `os.OnSignal`.
- Drive multi-target release packaging from `mehkfile` inside `mehc` with a
  single shared worker and memory budget rather than spawning parallel `mehc`
  processes from `./package`.
