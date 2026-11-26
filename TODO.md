# TODO

See [compiler status](../meh-docs/compiler-status.md) for findings and the
[wish list](docs/wishlist.md) for longer-term ideas.

The six release build targets are macOS, Linux and FreeBSD on AMD64 and
ARM64.

## v0.80.0 assembly acceptance

- Accept hand-written and compiler-generated ARM64 and AMD64 assembly for
  Linux and FreeBSD ELF and macOS Mach-O. Cover common directives, AMD64 AT&T
  and Intel forms, macros and `.S` preprocessing. Preserve symbol binding,
  relocations, TLS, unwind and debug information. Diagnose unsupported
  constructs at the source location.
- Run `tests/toolchain/assembly_acceptance_test.sh COMPILER inventory` against
  the [pinned corpus](tests/toolchain/fixtures/assembly_acceptance/upstream.tsv)
  and compiler-generated inputs. Run `gate` across all six targets with
  external assemblers and preprocessors denied. Use the built-in `mld`
  linker. Compare bytes and normalised object metadata, then run the runtime
  control on each target.
- Resolve the remaining guarded corpus failures. Preserve Mach-O personality
  and LSDA unwind data, match Linux AMD64 runtime context encodings and cover
  the remaining GNU 2.45 AVX and LSE instruction forms. Expand `.S`
  preprocessing for compiler-rt and FreeBSD sources and support generated
  Clang and GCC assembly, including its debug directives.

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

## Native code generation and runtime

- Support `@manual` ownership (`manualSlice`, `manualSliceField`,
  `manualTuple`, `manualInterface`) in `amd64-native` and run the Linux
  teardown fixture (`teardown_cancellation_test.sh`) across all cases.
- Extend Linux AMD64 parked-stack compaction when channel and select queues
  can hand off ownership of published frame addresses.
- Unify ownership, `@manual` lifetimes, borrows and cancellation scopes in a
  shared mid-level lowering layer above the native backends, replacing
  per-backend `ScalarExpressionTypes` opt-in flags while staying within the
  2 GB Linux build memory budget.

## Acceptance and builds

- Verify compiler builds and archive relocation across the six release targets.
  Cover glibc and musl on Linux. Verify Ennui, freestanding and foreign-library
  contracts separately.
- Verify isolated installation with matching providers on the remaining hosts.
  Reproduce native self-build sensitivity to source and import order on Linux
  AMD64. Darwin ARM64 passed reversed source discovery and reordered
  independent imports.
- Resolve image and profiler failures and INI and OS fixture assumptions.
- Extend Darwin pre-analysis reuse to other hosts. Test invalidation for
  sources, imports, tools, providers, SDKs, link options and mapped images.
- Verify selective rebuilding, relinking, output restoration and safe
  eviction. Restore unchanged-build reuse for external archives and keep
  cache records isolated across target OS, architecture, ABI and toolchain.
- Separate runtime and standard-library binding from user object emission.
  Derive compiler compatibility keys automatically alongside
  `--cache-compiler-epoch`.
- Measure warm-build time and cold-build memory by phase with the Butterd
  reproducer. Budget concurrent compiler jobs from effective CPUs and memory
  headroom. Preserve `MEHPROCS` and generated-programme `--workers` semantics.
- Verify a one-build Linux upgrade from the previous binary release within
  2 GB with swap disabled. Reduce compiler object encoding memory and repeat
  the pinned ARM64 musl run in the 1,907 MiB guest.
