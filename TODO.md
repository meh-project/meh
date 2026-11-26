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
  external assemblers and preprocessors denied. Allow `ld.lld` for FreeBSD
  linking. Compare bytes and normalised object metadata, then run the runtime
  control on each target.
- Resolve the guarded corpus failures on all six targets. ARM64 still rejects
  `division`, `float-arithmetic` and `float-conversion`. AMD64 still rejects
  `intel-switch`, the AVX cases and `x87`. Follow up the `preprocessor`,
  `debug-line`, unwind and relocation comparisons on both architectures.
- On FreeBSD ARM64 and AMD64, make `runtime-execution` link with the allowed
  `ld.lld` entry. The hosted build currently requests Clang. Run the pinned
  GNU assembler 2.45 reference cases on Linux and FreeBSD.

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

- Cover AMD64 tuple maps and inline aggregate channel payloads. On Linux AMD64,
  `teardown_cancellation` rejects the `tuple-map` value before execution.
- Cover manual class initialisation and destruction, nullable and managed
  record fields, borrowed results and union or variant cleanup. The Linux AMD64
  teardown fixture also rejects `manualSlice` and a string slice whose bound
  suspends when unsupported cases are isolated.
- Complete the Linux AMD64 hosted matrix. The bounded legacy run passed the
  tuple-list cancellation and allocation checks before timing out during
  `coroutine_string_operand_lifetimes`.
- Cover indirect coroutine spawning with borrowed and pair arguments.
- Reduce Linux AMD64 stack setup and copying costs. Extend parked-stack
  compaction when channel and select queues can hand off ownership of
  published frame addresses.
- Verify cleanup of heap-owned and frame-backed results during cancellation
  across AMD64 shared-provider boundaries.
- Verify full frozen-seed promotion on Linux ARM64 and AMD64 musl after the seed
  version checks. The ARM64 seed was killed during LLVM IR generation in the
  4 GB guest. Reproduce any embedded callback export failure during promotion.
- Reduce AMD64 large-frame parameter homes, spills and alignment stack traffic.
  Avoid saving dead reference operands and prove map origins so generic
  cleanup does not keep whole call chains cancellable.
- Extend unrolling and `speed` profitability analysis beyond fixed-trip
  integer loops. Evaluate frame layouts in encoded-size tests beyond small
  call-free functions. Profile repeated ARM64 frame and instruction analysis.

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
