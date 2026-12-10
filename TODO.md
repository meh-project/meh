# TODO

See [compiler status](../meh-docs/compiler-status.md) for findings and the
[wish list](docs/wishlist.md) for longer-term ideas.

The release build targets are macOS, Linux and FreeBSD on AMD64 and
ARM64, and Windows on AMD64.

## Shared sysroot toolchain module

- Extract the sysroot/toolchain resolver, downloader, SHA-256 verifier, and
  `~/.cache/meh/plugins/` manifest/cache layout from `mehc/tooling/toolchain/`
  into a shared `stdlib` package so standalone binaries (`mehc`, `ec`, and
  other tools) share one implementation without shelling out to `mehc`.
- Include all required target C/OS headers (`usr/include`, `bits/`, `sys/`,
  `machine/`, plus Linux kernel headers beyond `musl-dev` where needed)
  whenever a platform sysroot package is installed, so no separate headers
  flag or layer is needed.
- Auto-discover already-installed sysroots from the shared cache when
  `--sysroot` is omitted for a cross target, without silent background
  downloads. In interactive `mehc` builds, prompt the user to install a
  missing sysroot on demand; in non-interactive or offline builds (and in
  tools like `ec`), require an explicit fetch flag/subcommand and print a
  diagnostic hint.
- Keep `gnu` and `musl` targets distinct: auto-map `*-linux-musl` and
  `freebsd/*` to their matching cached toolchains, always let explicit
  `--sysroot` win, and never silently substitute a musl sysroot for
  `*-linux-gnu`.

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
