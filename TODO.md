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

- Cover AMD64 managed fields and collections, callable captures and interfaces,
  repeated ordinary defers, managed globals and imported-module initialisation.
- Cover manual class initialisation and destruction, nullable and managed
  record fields, borrowed results and union or variant cleanup.
- Verify aggregate and multiple-result call ABIs, callbacks, indirect
  recursion and frame roots.
- Cover managed and indirect coroutine spawning, managed channel payloads and
  cleanup on cancellation.
- Initialise the coroutine scheduler when a macOS ARM64 programme calls
  `os.OnSignal` through the shared standard library. Reproduce with
  `tests/toolchain/signal_lifecycle_test.sh`.
- Reduce Linux AMD64 stack setup and copying costs. Extend parked-stack
  compaction when channel and select queues can hand off ownership of
  published frame addresses.
- Preserve provider-side destruction through collection callbacks and
  distinguish heap-owned and frame-backed results during cancellation.
- Fix the frozen Linux seed's embedded callback exports. Test debug and
  sanitised Linux ARM64 ELF library builds.
- Reduce AMD64 large-frame parameter homes, spills and alignment stack traffic.
  Avoid saving dead reference operands and prove map origins so generic
  cleanup does not keep whole call chains cancellable.
- Extend unrolling and `speed` profitability analysis beyond fixed-trip
  integer loops. Evaluate frame layouts in encoded-size tests beyond small
  call-free functions. Profile repeated ARM64 frame and instruction analysis.

## Linking

- Implement freestanding ELF `MEMORY`, `INCLUDE` and separate load and run
  addresses with `AT` and `AT>`. Add program headers used by kernel fixtures.
- Cover fully static hosted Linux ELF linking, custom entry points and TLS
  relocations from foreign objects. Validate glibc and musl.
- Cover lazy Mach-O libraries and frameworks, foreign TLS relocations and
  unwind records. Improve Intel dead stripping for relocations with addends.

## Correctness and diagnostics

- Define and test precedence, associativity and evaluation order across the
  native backends and interpreter. Fix compound field evaluation.
- Instrument generated memory accesses for AddressSanitizer. Support
  ThreadSanitizer CIE augmentation `zPLR`.
- Diagnose out-of-range caller-created linker Unit targets and intermittent
  Apple weak-absolute binding differences. Avoid quadratic diagnostic sorting.
- Release pending results and partially constructed classes on cancellation
  in native ARM64. Reproduce with `owned_results` and `class_construction`.

## Acceptance and builds

- Verify compiler builds and archive relocation across the six release targets.
  Cover glibc and musl on Linux. Verify Ennui, freestanding and foreign-library
  contracts separately.
- Verify isolated installation with matching providers on the remaining hosts.
  Reproduce native self-build sensitivity to source and import order.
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
