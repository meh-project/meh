# TODO

See [compiler status](../meh-docs/compiler-status.md) for findings and the
[wish list](docs/wishlist.md) for longer-term ideas.

The release build targets are macOS, Linux and FreeBSD on AMD64 and
ARM64, and Windows on AMD64.

## Standard library

- Split URL/URI parsing (`URL`, `QueryValues`, `QueryPair`, `Parse`, `ParseQuery`,
  relative resolution, formatting) into `stdlib/net/url` depending only on
  `strings` and `net`, and delegate `stdlib/http/url.meh` to it while preserving
  HTTP-specific validation and compatibility.
- Add a dedicated `stdlib/filepath` module building on the path primitives in
  `stdlib/os` (`Clean`, `Join`, `Split`, `Dir`, `Base`, `Ext`, `IsAbs`, `Abs`,
  `Rel`, `ToSlash`, `FromSlash`, `SplitList`, `VolumeName`, `Match`, `Glob`,
  `Walk`) together with platform-specific common directories (home, temp,
  config, cache, data, state, runtime, and app-scoped helpers) supporting XDG
  Base Directory environment variables (`XDG_CONFIG_HOME`, `XDG_CONFIG_DIRS`,
  `XDG_DATA_HOME`, `XDG_DATA_DIRS`, `XDG_CACHE_HOME`, `XDG_STATE_HOME`,
  `XDG_RUNTIME_DIR`) on Unix-likes, native macOS `Library/` locations, and
  Windows `%APPDATA%`/`%LOCALAPPDATA%`/`%USERPROFILE%`/`%TEMP%` (unifying with
  `stdlib/platform`).
- Re-home stdlib sub-packages under existing parents (`image/{bmp,jpeg,png,svg,webp}`,
  `math/{floatbits,big,rand}`, `term/{ansi,linedit}`, `text/tab`,
  `test/benchmark`, `args/completion`, `net/resolver`, `fs/watcher`).
- Group compression, archive and document-format packages under
  `compress/{deflate,gzip,zlib,huffman}`, `archive/{ar,tar}` and
  `formats/{ini,markdown}`, updating imports in `stdlib/`, `mehc/`, `tests/`,
  `../meh-tests` and `../meh-bench`.
- Group toolchain/linker internals under `object/{elfobj,macho,tapi}`,
  `asm/{amd64,amd64obj,arm64,arm64obj,nativeasm}` and
  `link/{macholink,darwinlink,pelink,appletools}`, and regenerate
  `meh-docs/reference/`.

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
