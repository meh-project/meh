# TODO

Prioritise native CPU functionality and correctness, with measured optimisation
throughout the release milestones.
Keep v3 able to build frozen v4. Use v4 for live compiler fixpoints and keep
native-mld references and accepted amd64 output controls passing. Findings are in
[compiler status](../meh-docs/compiler-status.md); deferred ideas belong in the
[wish list](docs/wishlist.md).

## v0.79.0 assembly acceptance

- Bring the stripped macOS AMD64 compiler below 20,000,000 bytes for both
  linkage modes. Size builds meet the limit. The embedded `balanced` release
  build still exceeds it. Keep ARM64 below that limit and shared executables
  appreciably smaller than static on both architectures. Revisit the 15 MB
  AMD64 target after the assembly work.
- Accept likely hand-written and compiler-generated ARM64 and AMD64 sources
  through the in-process assembler for Linux and FreeBSD ELF and macOS Mach-O. Cover
  common GNU and LLVM syntax, including AMD64 AT&T and Intel forms,
  directives, expressions, assembler macros and preprocessing for `.S` files.
  Preserve symbol binding, relocations, TLS, unwind and debug information.
  Diagnose unsupported constructs at the source location.
- Use `tests/toolchain/assembly_acceptance_test.sh COMPILER inventory` to
  reproduce source, encoding, object and routing gaps across all six targets.
  The fixture catalogue pins LLVM MC and compiler-rt to `llvmorg-23.1.6`,
  GNU GAS to `binutils-2_45`, musl to `v1.2.5`, and FreeBSD to
  `release/15.1.0` (15.1-RELEASE). Include the repository runtime and Clang
  and GCC output. Scope the corpus to the shipped 64-bit backends and ABIs.
  Exclude 32-bit x86 and arm64e for that reason. Instructions outside the
  selected CPU profiles belong in their own profile checks.
- Require the same script's `gate` mode to pass all six targets with external
  assemblers and preprocessors denied. Allow `ld.lld` for FreeBSD linking.
  Compare fixed bytes, equivalent instructions and normalised object
  metadata against separate reference runs. Link and execute the runtime
  control on each target. The v0.79.0 release scripts run this gate before
  staging or publishing archives.

## v0.80.0 Cortex-A76 acceptance

- Complete `--cpu=cortex-a76` as an explicit assembler and code-generation
  profile for 64-bit Raspberry Pi 5, 500 and 500+. Keep CPU selection independent
  of the OS and ABI. Apply the v0.79.0 acceptance criteria to the ARM64 corpus
  with the A76 profile selected. Verify its feature policy against reference
  tools and the features exposed by Linux on BCM2712 hardware. Cover admitted
  instructions, rejection of unavailable instructions, and native build and
  run on a representative Pi. Check that assembly directives respect the
  selected profile's feature limits.
- Extend `.prefalign` to functions sharing an ELF code section and cover the
  remaining Advanced SIMD widening, permutation and interleaved load forms
  emitted by the Ennui network test shim when auto-vectorised.

## v0.81.0 or later Cortex-A53 acceptance

- Add a Cortex-A53 profile for 64-bit Raspberry Pi Zero 2 W. Validate its
  feature boundaries against the same ARM64 corpus and run representative
  programmes on the board.

## LLVM removal

- Add native WebAssembly code generation and WASI linking so those targets
  can build without LLVM. Cover module validation and WASI execution before
  retiring the experimental LLVM-backed path. No release milestone is set.
- Separate library ABI metadata and constant folding from the LLVM emitter
  so native builds can use them independently. Measure the compiler size
  with the LLVM emitter omitted when a native WebAssembly backend is ready.
- Track native builds that still require external linkers or foreign-language
  compilation. Migrate historical LLVM comparison tests to native assertions
  where they still cover supported behaviour.
- Verify self-hosting on macOS and Linux and cross-build and relocate FreeBSD
  archives on ARM64 and AMD64 with external tools blocked. Check relocated
  macOS and Linux archives on both architectures. Cover glibc and musl before
  publishing compiler sizes.
- Continue NetBSD and OpenBSD work on a best-effort basis. Native OpenBSD
  linking must retain the platform's ELF and indirect-branch protections.

## Native linker coverage

- Extend freestanding ELF scripts with `MEMORY` regions, `INCLUDE`, and
  separate load and execution addresses via `AT` and `AT>`. Extend
  `PHDRS` beyond the current load and stack headers where kernel fixtures
  require it. Verify the ELF layout and raw image against reference links.
- Extend hosted ELF linking to fully static system links, supported custom
  entry points, scripts and linker flags, and additional TLS relocations
  from foreign objects. Verify Linux with glibc and musl and cross-build
  FreeBSD for ARM64 and AMD64. Track sanitiser runtime linking separately
  from compiler instrumentation.
- Extend Mach-O linking for lazy libraries and frameworks, foreign TLS
  relocations and unwind records with personality and LSDA data. Add
  fixtures for each newly supported case on macOS ARM64 and AMD64. Keep
  LLVM bitcode and LTO inputs on the explicitly supported external-tool path
  and report them clearly when a build requires in-process tools.

## Memory tracing

- Resolve the LLVM full-runtime concurrent `bytesZeroRaw` crash before
  accepting LLVM traces on Linux amd64.
- Add source and ownership metadata and preserve partial captures on abnormal
  termination.

## Native CPU backends

- Finish amd64 lowering: remaining managed fields and collection
  types, callable captures/interfaces, repeated ordinary defers, managed globals
  and imported-module initialisation.
- Complete value ownership: manual class initialisers/destructors, nullable and
  managed record fields, borrowed results, union/variant storage and cleanup.
  Keep unsupported layouts explicitly rejected until lifetime controls pass.
- Complete public/foreign call ABIs, aggregate and multiple results, callbacks,
  indirect recursion and precise frame roots.
- Complete managed/indirect coroutine spawning and remaining managed channel payloads,
  diagnostics, TLS, stack growth and cancellation cleanup.
  Preserve runtime layouts and lifetimes.
- Fit larger Linux AMD64 parked coroutine sets within a 256 MB cgroup limit.
  Include page-table charge and gate stack promotion on the mixed spawn
  workloads and small-server measurements. Parked-stack compaction needs an
  ownership protocol for frame addresses published in channel and select queues.
- Complete native shared standard-library providers, including exported
  contracts, foreign sources, archives, discovery and matching runtime imports.
  Preserve provider-side destruction and cancellation across collection callbacks.
  Track mixed record and owned results across suspension, distinguishing
  heap-owned records from frame-backed storage during cancellation.
- Improve hosted Intel Mach-O dead stripping when relocations with addends
  force conservative retention.
- Reconcile the frozen Linux seed's embedded/static callback-export limitation.
- Complete required amd64 instruction families, ELF relocations and producer
  integration, including Linux/BSD ABI coverage.
- Complete remaining ARM64 ELF library configurations and verify tool
  discovery on target hosts. Cover debug and sanitiser builds separately.

## Source organisation

- Continue splitting oversized analyser, lowering and build-driver sources into
  focused files as those areas are changed. Preserve method spacing and comments.

## Correctness repairs

- Resolve the unwanted `mehfn.anyBoxTeardownFinish` import in LLVM Darwin
  `--runtime none --opt debug` shared libraries loaded by a C consumer.
- Support late `dlopen` of LLVM x86-64 Linux shared libraries with embedded
  runtime TLS on musl. Startup loading works, but initial-exec TLS prevents
  late loading with both retained and stripped symbols.
- Define simple, memorable rules for operator precedence, associativity and
  evaluation order, including calls and assignments; document them and enforce
  them consistently across native backends, LLVM and the interpreter.
- Repair compound field evaluation order.
- Instrument generated memory accesses for ASan; current interception checks do
  not detect out-of-bounds raw Meh loads and stores.
- Return a diagnostic for out-of-range caller-created linker Unit targets.
- Support ThreadSanitizer unwind inputs with CIE augmentation `zPLR`.
- Diagnose intermittent Apple weak-absolute binding differences.
- Reconcile native/LLVM runtime callback export parity (`.dealloc.finish`).
- Repair LLVM mixed-ownership function-value crashes and borrowed class and
  list-field lifetimes when a call replaces the field.
- Fix the Darwin ARM64 LLVM `owned_arguments` coroutine crash with
  `--runtime full --opt balanced`. The control passes with `--opt none`.
- Release pending results and partially constructed classes on cancellation
  in native ARM64 and LLVM. Reproduce with `owned_results` and `class_construction`.
- Restore LLVM runtime archive ABI wrapper exports and matching C headers.
- Use the SysV C output-pointer ABI for LLVM three-word multiple-result exports.
- Fix LLVM channel-list slicing, which increments the channel element-size
  field as if it were a reference count.
- Repair LLVM final-index IR after body-step loops and signed affine wrapping
  for `i + INT64_MAX`.
- Make LLVM stdlib linkage independent of a literal `/stdlib/` path component.
- Resolve unused profiling declarations that fail non-debug IR anonymisation.
- Resolve native self-build sensitivity to source/import order and the auxiliary
  LLVM self-build's aggregate/pointer mismatch.

## Acceptance and installation

- Resolve the full-compiler ARM64 LLVM call-contract timeout; complete execution
  assertions within an established resource budget.
- Restore unchanged-build reuse for external archives.
- Verify source, tool, provider, SDK and link-option cache invalidation, native
  scalar-object cache integration and mapped-image identities on other hosts.
- Verify isolated installation with freshly matching providers and LLVM absent.
  Keep installed tools and frozen bootstrap artefacts unchanged.
- Complete Darwin ARM64/Rosetta, Linux amd64, BSD and physical Intel acceptance;
  keep unavailable hosts outstanding. Verify Ennui and freestanding
  contracts separately, including sanitiser and foreign-library boundaries.
- Resolve remaining image/profiler failures and INI/OS fixture assumptions.

## Cache latency and 2 GB builds

- Record selected sources, import lookups, tools, providers and object identities.
  Validate unchanged builds before loading and semantic analysis.
- Rebuild affected object units and their dependants. Relink when objects or
  link inputs change. Restore missing outputs from matching cache records.
  Evict superseded objects after publication when no build still uses them.
- Separate Meh runtime and standard-library binding from user object emission
  so static and shared packages can use the same user objects.
- Keep cache records independent across target OS, architecture, ABI and
  toolchain. Extend the four-target archive checks to executable builds.
- Measure remaining warm-build time and cold-build memory by phase, including
  child tools. Retain Butterd's 16.72 s cold and 13.47 s cached reproducer.
- Derive compiler compatibility keys automatically. Development builds can
  currently assert compatibility with `--cache-compiler-epoch`.
- Bound concurrent compiler jobs using effective CPUs, host/container memory
  limits and measured headroom. Default to one job when capacity is unknown;
  explain capacity in verbose output. Preserve `MEHPROCS` and generated
  programme `--workers` semantics.
- Verify the CI upgrade build on a typical Linux VPS or CI runner with 2 GB
  of RAM and swap disabled. Download the latest Meh source package, install
  the previous release's binary package, and use it to build a working compiler
  from the downloaded sources without running out of memory. This gate covers
  one build. The three-generation fixpoint is a separate release check.
  The pinned one-worker ARM64 musl build completes in a 3,072 MiB guest
  with a sampled peak of about 1,883 MiB. The 1,907 MiB no-swap guest
  reaches compiler object encoding before it exhausts memory. Reduce the
  encoding peak and repeat the upgrade test at the lower limit.

## Optimisation across release milestones

- Extend unrolling beyond straight-line fixed-trip integer loops where it
  improves measured run time. Extend `speed` profitability analysis, and
  extend encoded-size comparisons beyond small call-free functions, including
  alternate frames and data layouts.

- Use representative workloads to identify bottlenecks as each milestone
  progresses. Measure improvements and rerun the affected acceptance checks.
- Profile ARC traffic in real workloads, including redundant retains/releases,
  copies and refcount contention; reduce ownership overhead while preserving
  allocation and lifetime contracts.
- Avoid quadratic diagnostic ordering so large error sets report promptly.
- Profile native compiler, linker, runtime and stdlib workloads before selecting
  optimisations; compare generated-programme runtime and binary size with LLVM.
- Reduce AMD64 instruction count in shared compiler builds. Extend direct
  scalar operands to list and class-field compounds while preserving operand
  evaluation order. Plan outgoing call space with the frame to eliminate
  repeated alignment pushes and pops. Extend direct argument placement and
  avoid saving reference operands when the caller has no later use. Track
  promotable scalar homes separately from addresses observed by the runtime,
  including above the 512-byte frame promotion limit. Measure parameter
  homing and frame setup against matched LLVM assembly.
- Aim for 15,000,000 bytes for stripped macOS AMD64 `mehc` with shared runtime
  and stdlib. Matched balanced builds measured 20,189,392 bytes on AMD64 and
  13,078,032 bytes on ARM64, with 18,416,114 and 12,209,604 bytes of machine
  code respectively. Track executables, shared providers and static builds
  separately. Prioritise large-frame parameter homes and spills, then prove
  origins for maps whose generic cleanup still keeps whole call chains
  cancellable. Export-rooted dead stripping produced no provider size gain.
- Reduce ARM64 function-emission time while preserving generated code quality.
  Measure repeated frame and instruction analysis, stack forwarding and copies
  of instruction lists. Profile reachability and shared stdlib emission with
  the same compiler workload.
- Use eleven paired timing/RSS trials, with twenty-one-pair follow-ups when
  ambiguous. Preserve normal-concurrency performance; the +10 MB trial allowance
  does not relax the 2 GB build requirement.

Broader ARM64 coroutine frame recovery remains deferred.
