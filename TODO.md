# TODO

Prioritise native CPU functionality and correctness; optimise after LLVM independence.
Keep frozen-v3 compatibility, native-mld references, Darwin fixpoints and accepted
amd64 output controls passing. Current findings are in
[compiler status](../meh-docs/compiler-status.md); deferred ideas belong in the
[wish list](docs/wishlist.md).

## Immediate stdlib work

- Investigate the rejected compressed-alpha WebP fixture.
- Reorganise oversized stdlib sources, prioritising TLS, runtime and HTTP.
  Review SVG, PNG, OS, net, Mach-O linking, JPEG, image, gzip, deflate, crypto,
  completion, BMP, args and ANSI for focused splits, clearer dispatch and
  readable lookup tables.

## Memory tracing

- Validate tracing on Linux amd64. Resolve the LLVM full-runtime concurrent
  `bytesZeroRaw` crash before accepting LLVM traces.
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
- Preserve provider-side destruction when consumers release opaque shared handles.
- Complete managed/indirect coroutine spawning and remaining managed channel payloads,
  diagnostics, TLS, stack growth and cancellation cleanup.
  Preserve runtime layouts and lifetimes.
- Build fresh runtime/stdlib providers natively; integrate foreign sources,
  archives, metadata, provider discovery and required platform tools.
- Repeat the Linux amd64 three-generation fixpoint with fresh native runtime
  and shared stdlib providers and LLVM code-generation tools denied. Select the
  native backend by default once it passes and retain explicit LLVM selection.
- Reconcile the frozen Linux seed's embedded/static callback-export limitation.
- Complete required amd64 instruction families, ELF relocations and producer
  integration, including Linux/BSD ABI coverage.
- Complete remaining ARM64 ELF library configurations and verify tool
  discovery on target hosts. Cover debug and sanitiser builds separately.

## Source organisation

- Continue splitting oversized analyser, lowering and build-driver sources into
  focused files as those areas are changed. Preserve method spacing and comments.

## Correctness repairs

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
- Declare managed runtime references emitted in freestanding LLVM IR.

## Acceptance and installation

- Resolve the full-compiler ARM64 LLVM call-contract timeout; complete execution
  assertions within an established resource budget.
- Restore unchanged-build reuse for external archives.
- Verify source, tool, provider, SDK and link-option cache invalidation, native
  scalar-object cache integration and mapped-image identities on other hosts.
- Verify isolated installation with freshly matching providers and LLVM absent.
  Keep installed tools and frozen bootstrap artefacts unchanged.
- Complete Darwin ARM64/Rosetta, Linux amd64, BSD and physical Intel acceptance;
  keep unavailable hosts outstanding. Verify WASI, Ennui and freestanding
  contracts separately, including sanitiser and foreign-library boundaries.
- Resolve remaining image/profiler failures and INI/OS fixture assumptions.

## Cache latency and 2 GB builds

- Attribute cache-hit latency and cold-build memory by phase, including child
  tools; remove unnecessary cache-hit work without weakening invalidation.
- Reduce analysis time on warm builds. Use Butterd's 16.72 s cold and 13.47 s
  cached builds as a reproducer. Measure source loading, name and type analysis,
  and native input validation separately before changing the cache path.
- Bound concurrent compiler jobs using effective CPUs, host/container memory
  limits and measured headroom. Default to one job when capacity is unknown;
  explain capacity in verbose output. Preserve `MEH_LLVM_SHARDS`, `MEHPROCS` and
  generated-programme `--workers` semantics.
- Reduce the serial/shared peak and prove a cold build of matching native
  providers plus the three-generation compiler fixpoint on 2 GB without swap
  or OOM termination. A concurrency cap alone does not meet this gate.

## After functional acceptance

- Profile ARC traffic in real workloads, including redundant retains/releases,
  copies and refcount contention; reduce ownership overhead while preserving
  allocation and lifetime contracts.
- Avoid quadratic diagnostic ordering so large error sets report promptly.
- Profile native compiler, linker, runtime and stdlib workloads before selecting
  optimisations; compare generated-programme runtime and binary size with LLVM.
- Use eleven paired timing/RSS trials, with twenty-one-pair follow-ups when
  ambiguous. Preserve normal-concurrency performance; the +10 MB trial allowance
  does not relax the 2 GB build requirement.

Broader ARM64 coroutine frame recovery remains deferred.
