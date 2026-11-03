# TODO

This file lists work still to be done. Remove finished items and trim partial
items to their remaining work.

## Highest-priority general follow-up

- **Run child mehkfiles:** add a simple mode that discovers `mehkfile` files in
  subdirectories and runs each child's own build plan.

## Semantic and assignment hunts

- **Sensible, safe zero-values:** audit variables, constants and every supported
  type across native/LLVM/script execution and runtime operations. Continue with
  remaining record/variant operations, collection cases, missing elements,
  closed-channel results and synchronisation values.
  Verify reads, calls, copying, mutation and
  destruction; see the [initial audit](../meh-docs/audits/zero-values-2026-11-02.md)
  and [continued repairs](../meh-docs/audits/zero-value-hunt-2026-11-02.md).
- **Pointless assignments:** hunt duplicate initialisation, zero assignments
  already guaranteed by the language/runtime, overwritten values, self-assignment
  and unnecessary argument/expression staging. Extend the current scalar
  dead-store work in small, independently verified steps. Prove absence of an
  intervening observation and preserve right-hand-side effects, ownership,
  aliasing, atomic/volatile accesses, roots and cancellation. A safe zero-value
  alone does not prove that a particular assignment is redundant.

## Wish list: language design

- **First-class tuple types:** generic inference already supports tuple
  arguments and channel payloads. Define explicit tuple type syntax and ABI
  contracts for globals, fields, interface parameters and C-boundary values.
  The parser still expects a named type for explicit channel element types;
  keep these language-design additions separate from backend coverage.
- **Managed fields in untagged unions:** unions have no discriminator, so
  cleanup cannot identify the active overlapping arm. Supporting managed
  payloads requires a language and ABI change; use tagged `variant` values for
  managed cases.

## Wish list: toolchain compatibility

- **Reconcile the native runtime audit:** its Darwin signal-setup prohibition
  rejects the existing `_sigaction` calls in `context_darwin_arm64.s`. This
  predates the bootstrap extraction; retain the check until the runtime policy
  and assembly implementation have been reconciled.
- **Reconcile Apple weak-symbol reference controls:** investigate the unchanged
  weak-absolute `auto` override and weak-override masking/live assertions, which
  fail against Apple ld before comparing Meh output. Retain the independent
  assertions; see [source-isolation evidence](../meh-docs/audits/remaining-defects-2026-11-02.md).
- **Complete Ennui integration:** implement startup, ABI and memory handling
  using Ennui's canonical SDK definitions.
- **Finish WASI support later:** reconcile platform module overrides, missing
  OS declarations and runtime/frame-pointer capabilities. Keep this outside
  current native compiler-build acceptance; supply `FileInfo`, `StatInfo`, `Cwd` and a valid frame-pointer capability before hosted WASI acceptance.
- **Complete shared ARM64 consumers:** integrate the shared module into `mas`
  and `mob`. Independently validate additional instruction forms; keep
  optimisation, layout and object-format
  records with consumers. See the [assembler TODO](tools/mas/TODO.md).
- **Complete broader native acceptance:** after the user's audits, run the
  expanded object/ABI, ownership, debug/unwind, sanitiser and foreign-source
  matrices. Preserve explicit
  LLVM/alternative-linker choices and lazy foreign-compiler selection. Keep
  Apple ld as the general default until `mld` parity is signed off.
- **Bring native object emission to amd64:** after the current ARM64 work,
  apply the same structured lowering and native-object process to amd64.
  Implement only instruction forms required by Meh lowering, calling
  conventions and runtime; choose efficient encodings and combinations for
  those needs, and extend the subset when concrete requirements arise.
  Independently validate encoding, decoding, operands, formatting and fixups
  before integration. Eliminate mandatory `llvm-mc` and LLVM code-generation
  preparation from normal amd64 builds, while retaining explicit LLVM and
  compatible optional linkers using each target's established dialect.
  Preserve ABI, ownership, optimisation, debug/unwind information and static/
  dynamic policies; repeat object/reference, library, self-host and installed
  acceptance checks.
- **Validate additional foreign compiler dialects:** validate compile, link and
  cross-target behaviour before adding translations beyond the current
  Clang-style arguments. Preserve independent `--cc`/`--cxx` and `CC`/`CXX`
  selection, compatible wrappers and lazy tool resolution.

- **Extend hosted target acceptance:** rerun Linux runtime-symbol retention and application links with current code, and full Windows/BSD application links and execution with suitable sysroots. Validate WASI compiler-rt and module/runtime capabilities separately.
- **Finish experimental Mach-O linker parity:** cover weak-symbol subtraction, weak TLS, TLS initialiser/pointer sections, personalities, LSDA and unwind ranges crossing atom boundaries against Apple controls.
- **Extend native outputs beyond Darwin:** integrate ELF/POOKA writers and internal linking incrementally; prove cold/warm, shared/static, installed and self-host behaviour without implicit external build tools.

## Wish list: compiler maintenance

- **Improve the remaining libmehscript C wrapper:** preserve its embedding ABI
  while reducing the optional foreign-code dependency.
- **Review hardcoded compiler strings:** later, audit repeated strings and
  introduce named constants where shared meaning, reduced duplication and
  clearer names improve readability.

## Wish list: project tooling

- **Source module inventory:** provide a command that walks a Meh source tree,
  follows its imports and includes, and reports the Meh modules required to
  build it.

## Paused native ARM64 coroutine recovery

- Assess additional scalar slot reuse against the verified
  [dead-store candidate](../meh-bench/coro/results/scalar-stores-2026-11-02/README.md).
  Existing packing still uses interference from original writes, including the
  removed dead definitions. First report whether recomputing interference after
  removal shrinks any real frame. Require independent memory-use, lifetime and
  address-escape proofs; preserve outgoing arguments, roots, cancellation records,
  alignment, growth and relocation. Register-read contracts do not establish
  reusable stack storage.
- Compare the hot-path coverage of further slot reuse with the repeated Boolean
  normalisation identified in the [technique audit](../meh-bench/coro/results/call-contract-2026-11-02/frame-audit.md).
  Prove canonical values and dead NZCV flags before removing comparisons.
  Keep live-range splitting and argument-staging changes as separate experiments;
  general incoming-stack arguments, native-stack allocation and runtime arena
  changes remain deferred. Broader recovery acceptance is still outstanding.
- Complete final acceptance with all eight unchanged workloads at 1, 2, 4 and
  10 dynamic workers, default arenas and at least eleven alternating pairs;
  retain fresh LLVM controls, comparable historical results, p95 and peak RSS.
- Complete the remaining final runtime/context, ownership/cancellation,
  channel/select and cache acceptance checks against the final candidate.
- Refresh and verify the isolated installation with matching native shared
  providers after final compiler changes. Keep the user's installation untouched.

## Performance follow-up

On demand after functional acceptance; these investigations do not add release
gates.

After native object emission is complete, profile representative workloads
before selecting further optimisations. Measure compiler, runtime-library and
standard-library build costs separately. Compare generated programme runtime
and binary size with LLVM where relevant.

- **Portable bulk byte operations:** the completed
  [byte-loop audit](../meh-docs/audits/semantic-assignment-byte-loops-2026-11-03.md)
  found a faster raw-memory clone prototype. Design and validate a portable
  helper with script and minimal-runtime coverage before replacing the pure Meh
  library path. Keep cryptographic timing, overlap and partial-operation contracts.

### Compiler compilation cost

- **Benchmark the stable native candidate:** after audits, collect seven
  alternating cold/warm static/dynamic complete-build pairs, separating
  compiler, runtime and standard-library costs. Use matched sources/options and
  authenticated builders; use `dist/` for a later stable baseline comparison.
  Confirm suspected regressions with fifteen pairs.
- **Reduce dynamic compiler rebuild costs:** profile repeated module analysis, input/provider validation, native generation and object construction. Preserve invalidation, ownership and failed-publication behaviour; keep opaque tools non-cacheable.
- **Avoid repeated runtime-prelude analysis for mehkfiles:** remove unnecessary
  native-runtime parsing from interpreted plan evaluation while preserving
  facade type checks, import validation and environment-dependent plans.
- **Make foreign-source cache validation cheaper than rebuilding:** revisit the
  deferred dependency-manifest work before enabling cache reuse; preserve
  invalidation for changed tools, headers, include searches and environment.
- **Reduce Darwin linker-cache validation cost:** avoid redundant provider
  parsing and hashing while preserving content-based invalidation, linker
  search semantics and correct handling of changed re-exports.
- **Measure target concurrency:** coordinate shared dependencies once before considering function-level parallelism.
- **Reduce LLVM preparation memory:** investigate bounding concurrent LLVM
  jobs while keeping partition count fixed. Profile scanning and
  internalisation; preserve generated output.
- **Investigate runtime object granularity:** measure whether splitting the
  static runtime into balanced, independently cached objects improves parallel
  or incremental builds, linking or executable code locality, while preserving
  ownership, ABI and dead stripping. Evaluate largest-first scheduling and
  investigate objects over 1 MB; measure compiler working-set and processor-cache
  effects for representative units.

### Coroutine numerical code

- **Defer general incoming-stack-argument optimisation:** measure many-argument
  call staging separately from the established-resume runtime experiment.
  Preserve argument ownership, stack growth and relocation; keep compiler
  implementation, correctness tests and self-hosting verification separate.
- **Extend allocation across proven coroutine boundaries:** investigate broader
  register allocation, its cost model, parallel-copy scratch traffic and SIMD.
  Preserve scalar identity when context relocation adjusts potential stack
  pointers; prove safety before allocating numeric GPRs across calls or
  suspension.
- **Broaden proven loop caching in coroutine numerical leaves:** investigate
  legal loop transformations and the remaining LLVM numerical gap. Preserve
  arithmetic order, ownership and suspension constraints, and regenerate code
  when register clobbers invalidate caching. Inspect emitted loops before
  changing allocation policy; reuse specialised floating-assignment lowering.

### Coroutine fanout

- **Close the remaining fanout performance gap:** measure current matched
  workloads, migration, allocation, registry and individual locks before
  choosing further arena or scheduler changes.
- **Extend direct-call argument transport:** measure allocator, registry and
  queue costs before extending the direct-call fast path to other arities or
  ownership classes. Preserve descriptor layout, wrapper frames and lifecycle
  publication; validate the entry on Linux when available.
- **Reduce shared lifecycle-lock contention:** measure contention and hold time
  per lock before changing synchronisation. Preserve joining, cancellation,
  completion, startup and creation-failure guarantees.
- **Evaluate scope block reuse:** investigate a cache policy that improves
  matched workloads without multiworker regressions. Preserve scope-pop
  lifetime, ownership and cache-drain checks.
- **Separate ID overhead from scoped scheduling in benchmarks:** compare
  equivalent task patterns when measuring registry overhead. Account for
  lexical-scope joining in bare `co` workloads.

## Apple framework performance investigations

Framework integration is deferred until workload measurements justify dispatch
and conversion costs. Preserve portable implementations and Meh semantics.

- **Accelerate vDSP/vForce/BLAS:** compare long numerical-array transforms,
  transcendental functions and matrix operations against generated NEON loops.
  Verify integer overflow, floating-point rounding, NaNs, signed zero and
  reduction order before selecting compatible operations. Meh float32 list
  elements currently occupy eight-byte slots; include packing, conversion,
  stride and ownership costs. Measure small-input dispatch thresholds as well
  as sustained throughput. Investigate Apple's
  [Accelerate documentation](https://developer.apple.com/documentation/accelerate).
- **Accelerate vImage:** compare colour conversion, scaling and image filtering
  using the existing straight-alpha RGBA8 image surfaces. Check premultiplication,
  colour space, row stride, overlap and pixel-rounding compatibility. Include
  temporary buffers, format conversion and dispatch thresholds; retain the
  portable path for incompatible formats and small images.
- **Compression:** compare compression/decompression workloads with existing
  gzip and image codecs. Check actual stream/container formats, checksums,
  streaming behaviour, error handling and truncated-input limits; a similarly
  named codec does not establish bitstream compatibility. Include buffer copies,
  allocation and call overhead when measuring useful input-size thresholds.
  Consult [Compression](https://developer.apple.com/documentation/compression).
- **Metal Performance Shaders:** investigate large batched image and matrix
  operations only after measuring CPU implementations. Account for device and
  pipeline creation, layout conversion, CPU/GPU transfers, command submission,
  synchronisation and shared-buffer lifetime. Determine batch and size thresholds
  including completion latency and peak memory; preserve portable CPU fallbacks
  and exact-result requirements. Consult
  [Metal Performance Shaders](https://developer.apple.com/documentation/metalperformanceshaders).

## Future test acceleration

After object emission is complete, measure remaining duplication and extend
existing parallel builds, fixture reuse and library caches. Preserve cold-cache,
negative, ABI, sanitiser and cross-backend acceptance coverage.

- **Reuse fixture compilations across suites:** identify identical configurations
  and share results only when inputs, compiler and tool identities match.
- **Group compatible sanitiser runs:** reuse builds without merging distinct
  configurations.
- **Reduce process launches:** batch small tests where semantics permit.
- **Share runtime/stdlib caches across compatible groups:** retain isolated and
  cold-cache gates.
- **Remove duplicate assertions:** preserve coverage of distinct behaviours.
- **Extend test tiers:** use measured coverage and costs to select regression,
  smoke and release groups.

## Compiler and dependency audit

- **Extend mapped-image cache identity to other hosts:** support targets beyond
  native Darwin/ARM64; keep tools with unestablished runtime inputs non-cacheable.
