# TODO

This file lists work still to be done. Remove finished items and trim partial
items to their remaining work.

Deferred ideas are in the [wish list](docs/wishlist.md).

Compiler and standard-library changes must remain buildable by the latest
frozen v3 bootstrap through its native backend. Verify the first-hop compiler
and its native mld output; the
[compatibility audit](../meh-docs/audits/mld-v3-bootstrap-compatibility-2026-11-08.md)
records the required explicit symbol-table result types. Keep this gate alongside
performance acceptance, with fresh matching providers and unchanged installed tools.

## Native CPU emission and LLVM independence

- Bring native amd64 to the release-build independence of native Darwin ARM64:
  ordinary programmes, runtime, stdlib and compiler self-hosting without LLVM IR,
  `opt` or `llc`. Follow the [delivery slices and acceptance gates](../meh-docs/investigations/amd64-native-independence/README.md).
  Extend [nested values and private record parameters](../meh-docs/audits/amd64-nested-arguments-2026-11-12/README.md)
  and [owned private results](../meh-docs/audits/amd64-record-results-2026-11-12/README.md)
  beyond [bounded flat addressable locals](../meh-docs/audits/amd64-record-addresses-2026-11-12/README.md),
  [bounded flat parameter addresses](../meh-docs/audits/amd64-parameter-addresses-2026-11-12/README.md)
  and [bounded flat temporary addresses](../meh-docs/audits/amd64-temporary-addresses-2026-11-12/README.md)
  to addressable nested records,
  borrowed/multiple record results, public record exports
  and minimal heap semantics. Extend the bounded
  [SysV foreign data-record calls](../meh-docs/audits/amd64-sysv-records-2026-11-12/README.md)
  to hosted linkage and general signatures,
  then runtime startup, indirect calls and owned values/modules,
  followed by fresh native providers and the native amd64
  three-generation fixpoint. The [first executable slice](../meh-docs/audits/amd64-native-executable-2026-11-09/README.md)
  covers entry, local calls and static ELF writing; imports and full runtime/provider
  linkage remain unsupported. The freestanding slice accepts user-owned `_start`,
  assembly and linker scripts for `none/amd64`, without automatic startup/full-runtime providers.
  Retain explicit LLVM reference builds and the same
  foreign-source/platform-tool allowances as ARM64. Scalar-object speed alone
  does not satisfy this goal.
- Complete externally observed owned C aggregate buffers for plain local bindings,
  projected/discarded calls and owned arguments. The
  [owned-field lifetime audit](../meh-docs/audits/amd64-owned-fields-2026-11-12/README.md)
  retains independent C/LLVM reproducers; fix these before expanding nested address admission.
- Reconcile the frozen Linux seed's embedded/static callback-export limitation
  with bootstrap fixtures before final self-hosting acceptance.
- Complete remaining amd64 lowering/runtime instruction families and CPU features,
  extending independent encoding/decoding/formatting and fixup controls beyond
  the verified control-flow, register, MOV/LEA addressing, integer-immediate,
  shift/rotate, scalar SSE2 and integer-product families.
- Complete remaining ELF metadata/relocation coverage and compiler producer
  integration. Prove Linux/BSD object/ABI acceptance beyond the verified
  ARM64/amd64 structured Mach-O/ELF controls and initial Linux amd64 C ABI,
  archive/shared-library and initial-exec TLS execution.
- Complete checked dynamic integer division/remainder diagnostics for native
  amd64. Resolve the baseline minimal-runtime `nilDeref` IR failure and validate
  minimal/freestanding diagnostic-provider linkage.
- Extend heap-free basic owned-result storage to union/variant values before
  enabling their direct or nested result layouts. Retain the explicit analysis
  rejection until independent lifetime controls pass; see the
  [plain-result ABI audit](../meh-docs/audits/basic-record-results-2026-11-12/README.md).
- Extend bounded amd64 scalar objects with recursive/indirect/foreign calls,
  general argument/result ABIs, aggregates, ownership, cancellation and coroutine
  growth/suspension. Complete runtime/library ABIs.
- Extend structured ARM64 emission to Linux/BSD and existing Ennui/freestanding
  formats, preserving SDK and linker-script contracts without LLVM extraction.
- Integrate native runtime/stdlib providers, foreign sources, archives, metadata,
  cache identities and lazy platform-tool selection. Retain explicit compatible
  tools; remove mandatory LLVM discovery from supported native builds after
  coverage passes. Keep WASI and explicit LLVM backend requirements separate.
- Verify fresh/warm caches and isolated installation with LLVM unavailable,
  sanitiser contracts, library/foreign boundaries and three fresh self-hosting
  generations with the established second/third fixpoint comparison.
- Complete local Darwin ARM64/Rosetta acceptance, matching Linux/BSD hosts and
  physical Intel execution. Missing hosts are outstanding gates. Repair the
  existing WASI `meh_current_fp` analysis failure, reproduced by the control and
  candidate in the runtime-foundations audit. Verify WASI and
  LLVM-free POOKA/ENCL separately. Update support/tool documentation and remove
  the wishlist item only after its replacement and acceptance are complete.

## Acceptance fixture maintenance

- Revalidate the full-compiler ARM64 call-contract LLVM run; native metadata
  checks pass, but LLVM again exceeds the unchanged 600-second limit during
  optimisation after emitting 459 MB of IR in 277 seconds. The
  [reliability audit](../meh-docs/audits/compiler-reliability-2026-11-11/README.md)
  retains per-backend phases, resource evidence and reproduction instructions.
  This resource gate remains open; a timeout is not an execution pass.

## Coroutine validation

- Revalidate the previously timed-out Linux/amd64 mixed-argument fixture at
  2/4/10 workers against the repaired runtime. The earlier
  [transport audit](../meh-docs/audits/coroutine-llvm-five-trial-2026-11-04.md)
  records its one-worker-only coverage; generic coroutine benchmarks do not
  establish this fixture's multiworker acceptance.

## Paused native ARM64 coroutine recovery

- Evaluate broader scalar recovery against the verified
  [dead-store candidate](../meh-bench/coro/results/scalar-stores-2026-11-02/README.md)
  and [technique audit](../meh-bench/coro/results/call-contract-2026-11-02/frame-audit.md).
  Require independent memory-use, lifetime and address-escape proofs; preserve
  outgoing arguments, roots, cancellation records, alignment, growth and relocation.
  Register-read contracts do not establish reusable stack storage.
  Keep live-range splitting and argument-staging changes as separate experiments;
  general incoming-stack arguments, native-stack allocation and runtime arena
  changes remain deferred. Broader recovery acceptance is still outstanding.
- Complete the remaining cache acceptance checks against the final candidate.
  Diagnose baseline cache-entry/reuse failures in `installed_provider_inputs_test.sh`
  and `dynlib_inputs_test.sh` before counting their warm-cache controls.
- Refresh and verify the isolated installation with matching native shared
  providers after final compiler changes. Keep the user's installation untouched.

## Compiler cache and 2 GB builds

- Attribute cache-hit latency and cold-build memory separately, including
  loading, analysis, emission, linking and child tools. Remove unnecessary
  cache-hit work while retaining source, tool, provider, SDK and link-option
  invalidation. The [earlier profile and rejected reader trial](../meh-docs/audits/amd64-broad-profile-2026-11-09/README.md)
  identify chunk assembly; preserve script compatibility before promotion.
- Add memory-aware admission for existing concurrent compiler jobs using
  effective CPU availability, host/container limits, current headroom and
  conservative workload measurements. Default to one job when capacity is
  unknown. Report capacity in verbose output and diagnose serial over-budget
  builds. Keep logical LLVM shards separate from simultaneous execution;
  preserve `MEH_LLVM_SHARDS`, `MEHPROCS` and programme `--workers` semantics.
- Reduce the serial/shared peak as necessary. After native Linux amd64
  independence, prove cold matching native providers and a three-generation
  fixpoint on 2 GB without swap or OOM termination. A concurrency cap alone
  does not meet this gate. Missing constrained-host evidence stays outstanding.
- Use eleven paired timing/RSS trials and twenty-one-pair follow-ups for
  ambiguous results. Preserve normal-concurrency performance; the +10 MB
  trial allowance does not relax the 2 GB completion gate.

- Attribute the small pooled forced-build wall-cost signal in the
  [native owned-result checkpoint](../meh-docs/audits/amd64-record-results-2026-11-12/README.md)
  before final compiler-performance acceptance; its twenty-one-pair follow-up
  is neutral, while the pooled wall interval remains above parity. Recheck the
  [narrow-record transport trial](../meh-docs/audits/amd64-narrow-addresses-2026-11-12/README.md)
  alongside it: pooled wall is +0.28%, with an interval touching parity and a
  neutral follow-up median; timing resolution leaves that signal unresolved.

## Performance follow-up

On demand after functional acceptance; these investigations do not add release
gates.

The [compiler, runtime and stdlib performance matrix](../meh-docs/investigations/performance-matrix-2026-11-05/README.md)
retains the target inventory, workloads, identities and raw evidence. Keep
screening opportunities separate from confirmed optimisation targets; compare
programme runtime and binary size with LLVM on each host independently.

### Matrix optimisation queue

The [replacement performance matrix](../meh-docs/investigations/performance-matrix-2026-11-05/README.md)
retains the full evidence and prioritised backlog. LLVM is a reference/control;
optimisation work targets the native replacement and its shared compiler, runtime
and stdlib paths.

- **Shared analysis:** reduce measured module-loading and analyser allocations
  before further instruction tuning. Attribute repeated lookups, temporary
  containers, string/byte copies and ownership traffic; inclusive allocation
  phases overlap. Use the broader profile's per-phase counts and unchanged
  amd64 object controls to select a bounded trial.
- **Native ARM64 compiler:** investigate register-copy analysis and ownership
  traffic during function emission, which takes about 46 seconds in the separate
  phase diagnostic. Preserve register effects, liveness and lifetime contracts.
- **Native amd64:** reduce the remaining ordered CallFP recurrence and
  FP/GP transport (about 4 ns/call above LLVM in the latest cohort) using the
  [latest amd64 audit](../meh-docs/audits/amd64-unused-staging-2026-11-09.md).
  Extend frame elimination to loops/FP parameters only with a complete CFG/home
  proof. Keep `Sum` selection/dispatch investigation separate
  (about 2.5 ns/call; the 2 ns stretch target remains open). Preserve exact FP,
  public interposition and ABI controls; require repeatable runtime gains with
  no reproducible runtime or peak-memory loss, including independent batches
  and layout controls. Full-programme native lowering remains separate.
- **Native scalar cache:** integrate the scalar-object branch with the general
  artefact cache; the current bypass affects Mach-O/ELF objects and the bounded
  Linux executable path.
- **Compiler ELF:** investigate provider-metadata parsing and duplicate validated
  object layouts as separate remedies. The [diagnosis and bounded copy trial](../meh-docs/audits/amd64-preserved-elf-2026-11-09.md)
  retain measured costs. Require a representative build gain before promoting
  the payload-copy trial; isolated bulk-copy throughput alone is insufficient.
- **Runtime:** investigate ownership and transient allocation costs using native
  profiles and lifetime proofs. Distinguish class counters from list/string
  activity, and acquisition counts from measured contention.
- **Stdlib:** prioritise native JSON marshalling and number conversion, followed
  by measured string, hex, UTF-8, sorting and big-integer costs. Preserve exact
  numerical/output and ownership contracts; validate proposed remedies separately.
- **Correctness and coverage:** resolve native time's unresolved `year` and
  compound field evaluation order. Reconcile INI/OS fixture assumptions and diagnose
  remaining image and profiler failures beyond the repaired Linux amd64 signal context. Retain LLVM-only anomalies as
  reference limitations rather than replacement optimisation tasks.
Audit copy necessity, hot-path byte loops and string/byte conversions before
choosing structural performance changes. Separate fixed-width loads/stores, bulk copies/fills and
required byte-wise algorithms. Record operation/byte counts, available bulk
helpers, ownership/lifetime proofs and boundary/alias coverage alongside
allocation and lookup costs.

After native object emission is complete, profile representative workloads
before selecting further optimisations. Measure compiler, runtime-library and
standard-library build costs separately. Compare generated programme runtime
and binary size with LLVM where relevant.

### Coroutine fanout

- **Reduce shared channel handoff bookkeeping:** trial the TLS lookup reduction
  on the empty transfer-cleanup path from the
  [channel profile](../meh-docs/audits/coroutine-channel-profile-2026-11-04.md).
  Keep LLVM-specific select-storage tuning as reference evidence, outside the
  replacement optimisation queue. Require matched timing/RSS acceptance.
- **Plan fanout registration/completion concurrency:** the
  [focused investigation](../meh-docs/audits/coroutine-fanout-focus-2026-11-04.md)
  reproduces negative worker scaling and lifecycle-lock hotspots. Preserve
  handle, join, cancellation and deadlock semantics. Keep lifecycle changes
  separate from arena/queue policy; neither the ambiguous virgin-store trial
  nor the regressing singleton scope trial is an accepted baseline.
- **Plan compact or paged registry metadata:** the completed
  [retention matrix](../meh-docs/audits/coroutine-registry-retention-2026-11-04.md)
  retains 56 MiB in seven arrays at one million issued IDs. Separate completion
  history from active-task storage; preserve old-ID waits, cancellation and
  stable parked-join identity. Do not repeat the rejected bulk-copy growth trial.
- Investigate the accepted capture-cleanup repair's measured 0.6–1.3%
  spawnburst timing cost when optimisation work resumes. Preserve the ownership
  and cancellation guarantees documented in the
  [repair controls](../meh-docs/audits/coroutine-blocker-repairs-2026-11-04.md).
- **Linux coroutine follow-up:** attribute the measured fanout/channel gaps and
  single-worker lifecycle sensitivity to configured worker count in the
  [Meh/Go comparison](../meh-docs/audits/linux-amd64-coroutines-go-2026-11-06.md).
  Full coroutine programmes still use LLVM on amd64; CPU attribution remains open.
- **Close the remaining fanout performance gap:** measure current matched
  workloads, migration, allocation, registry and individual locks before
  choosing further arena or scheduler changes.
- **Extend direct-call argument transport:** measure allocator, registry and
  queue costs before extending the direct-call fast path to other arities or
  ownership classes. Preserve descriptor layout, wrapper frames and lifecycle
  publication; validate the entry on Linux when available.
- **Reduce shared lifecycle-lock contention:** use the
  [acquisition-site results](../meh-docs/audits/coroutine-optimisation-trials-2026-11-04.md)
  to evaluate alternative shorter registry critical sections. Require neutral or
  better matched timings and memory use before changing synchronisation.
  Preserve joining, cancellation, completion, startup and creation-failure guarantees.
- **Evaluate scope block reuse:** investigate a cache policy that improves
  matched workloads without multiworker regressions. Preserve scope-pop
  lifetime, ownership and cache-drain checks.
- **Separate ID overhead from scoped scheduling in benchmarks:** compare
  equivalent task patterns when measuring registry overhead. Account for
  lexical-scope joining in bare `co` workloads.

### Linker

- **Extend shared byte-copy coverage:** the
  [accepted A64 mover](../meh-docs/audits/mld-indexed-copy-2026-11-06.md) improves
  native throughput to 27–30 GB/s and compiler/linker timings without RSS
  regression. [Checked image payload copies and reusable reader bounds](../meh-docs/audits/mld-image-bounds-2026-11-06.md)
  are accepted. The user now allows up to 10 MB additional peak RSS for
  performance trials; memory reduction is tracked separately below.
  Audit consuming append/prepend loops with alias/lifetime proofs before
  replacing them. The [growth-copy trial](../meh-docs/audits/mld-byte-growth-trial-2026-11-07.md)
  counts only 2.72 MB copied in compiler linking and confirms a 0.35% small-link
  regression; leave it unpromoted.
- **Reduce comparison entry and remaining temporary-register costs:** the
  [equal-word trial](../meh-docs/audits/mld-string-word-prefix-trial-2026-11-07.md)
  leaves compiler linking unresolved; its 3.33 million comparisons are mostly
  short or differ in the first word. [Arithmetic source forwarding](../meh-docs/audits/mld-arithmetic-copy-forwarding-2026-11-07.md)
  is accepted. Measure the remaining helper-entry cost before another loop
  trial. Callable leaves still exclude narrow integer results; preserve
  narrow-result ABI, partial-register, flag, call, label and stack behaviour,
  and retain all programme controls when extending those proofs.
- **Remove unnecessary copying before widening it:** reuse Darwin archive-index
  string-table slices within one parse; investigate signing page hashes over
  bounded ranges, owned image/signing buffers and owned input views. Preserve
  public input independence, backing-storage lifetimes and first-error order.
  Keep these trials separate from primitive changes and retention decisions.
  The [symbol string copy trials](../meh-docs/audits/mld-symbol-string-copy-trials-2026-11-07.md)
  remain unpromoted: planned allocation has an unresolved small-link gate;
  direct string copying improves compiler linking by 1.9% but confirms a 1.0%
  pingpong regression. Establish the programme effect before revisiting the
  runtime addition; do not repeat unchanged trials or weaken controls.
  The [relocation-span trial](../meh-docs/audits/mld-relocation-spans-2026-11-07.md)
  avoids 823,385 temporary reference copies and saves about 15.5 MiB linker RSS,
  but remains unpromoted after an unresolved shared small-link follow-up.
  Keep its committed interleaving/mutation coverage; do not repeat it unchanged.
- **Reduce fixed-width decoding and relocation overhead:** the byte audit counts
  2.21 million numeric reads over 8.4 MB; decoding takes about 308 ms including
  allocation and validation; the refreshed accepted-copy profile measures
  decoding at about 280 ms. Unrolled expressions have no clear static gain and
  increase shared-linker RSS; reusable scalar bounds are already accepted.
  [Stable relocation buffer references](../meh-docs/audits/mld-relocation-buffer-refs-2026-11-06.md)
  and [callable runtime leaves](../meh-docs/audits/mld-callable-runtime-leaves-2026-11-06.md)
  are accepted. The [refreshed accepted profile](../meh-docs/audits/mld-accepted-profile-2026-11-07.md)
  ranks ownership helpers at 31.6% exclusive, decoding at 17.6% inclusive,
  live relocation at 17.1% inclusive and symbol processing at 12.2% inclusive.
  The [profile after checked signing copies](../meh-docs/audits/mld-signing-copy-profile-2026-11-07.md)
  finds 29.9% ownership-helper self samples, led by decoding, atom tracing,
  relocation grouping, slot collection and string sorting.
  The [borrowed-list trial](../meh-docs/audits/mld-borrowed-list-read-trial-2026-11-07.md)
  removes scalar-read reference pairs but remains unpromoted after unresolved
  static follow-ups. Keep its committed lifetime coverage; do not repeat it
  unchanged. [Stable relocation parents and scalar byte operands](../meh-docs/audits/mld-stable-relocation-operands-2026-11-07.md)
  are accepted and eliminate 6.67 million temporary reference pairs per compiler
  link. Count remaining ownership arguments before broader borrowing. Omitting
  a managed-list receiver reference must still retain the loaded element; do
  not reuse the primitive finish path unchanged.
  The [owning class-list read trial](../meh-docs/audits/mld-class-list-read-trial-2026-11-07.md)
  preserves loaded-element ownership and improves compiler linking by 1.7%,
  but remains unpromoted after an unresolved small-link follow-up. Keep its
  committed destruction-count tests; do not repeat it unchanged. The
  [readonly validation-argument trial](../meh-docs/audits/mld-relocation-borrows-2026-11-07.md)
  covers 5.74 million argument-ownership requests and improves compiler linking,
  but remains unpromoted after an unresolved shared small-link follow-up.
  Keep that trial separate and do not repeat it unchanged. A fresh
  eleven-pair LLVM-generated diagnostic remains slower than native (1.84×
  compiler linking); switching backends does not close the gap.
  [Source-atom reuse](../meh-docs/audits/mld-source-atom-reuse-2026-11-07.md)
  is accepted. A [nested-scalar trial](../meh-docs/audits/mld-nested-scalars-trial-2026-11-07.md)
  activates preserved registers after isolating a cold map lookup, but shows
  no clear preliminary linker gain and remains unpromoted. The
  [callable release-tail trial](../meh-docs/audits/mld-callable-release-tails-2026-11-07.md)
  improves compiler linking by 3.3% and checking by 2.5%, but is rejected after
  confirmed depth/fanout/spawnlocal regressions. Isolate individual helpers,
  zero-count costs, code placement and changes outside the five hot entries
  before a narrower trial. Keep tail bodies out of inlining and preserve ABI,
  atomic ordering, exclusions and all programme controls.
  [Aligned relocation-record decoding](../meh-docs/audits/mld-relocation-records-2026-11-07.md)
  is accepted, replacing 1,646,770 four-byte reader calls with aligned word
  loads while preserving generic fallbacks and all 64 alignment layouts.
  Compiler linking remains 12.09× LLD in the same eleven-round cohort.
  The separate CPU diagnostic attributes most of the gap to user-space work.
  Trial redundant receiver protection for simple scalar class-field stores:
  generated decoder code retains/releases and repeatedly nil-checks the receiver
  for six ordinary assignments per record. Prove an owning local receiver and
  side-effect-free scalar RHS before omitting protection; preserve the first
  nil check and existing callback, borrowed, compound and instrumented paths.
  Count actual eligible stores and measure full compiler/programme effects.
  Audit remaining per-relocation byte reads/writes before broader borrowing.
  The earlier CPU sample ranks retain/release traffic in its captured latter
  portion; relocation application takes about 335 ms in the preceding coarse profile. Preserve
  lifetimes, endian, alignment, bounds, diagnostics and interpreter behaviour.
- **Diagnose intermittent Apple weak-absolute output:** identical inputs and
  command arguments omit strong weak-binding overrides: private in the earlier
  diagnostic and normal in the [arithmetic-forwarding trial](../meh-docs/audits/mld-arithmetic-copy-forwarding-2026-11-07.md).
  The existing assertion fails intermittently while
  baseline/candidate mld signed images match. Preserve the assertion and
  [recorded reference failure](../meh-docs/audits/mld-image-bounds-2026-11-06.md)
  while finding a deterministic Apple oracle.
- **Validate malformed caller-created Unit targets:** a raw external target
  index of 999 with five symbols produces a bounds panic on the baseline. The
  audit retains the failing fixture. Return a bounded diagnostic before indexing
  while preserving valid dead-reference handling and object-decoder diagnostics.
- **Diagnose external archive warm-cache reuse:** the explicit-archive cache
  test fails with an existing-output error on the fresh unchanged baseline and
  candidate, starting with native/plain. The lookup audit retains both failures;
  preserve its cold acquisition, snapshot and unchanged warm-reuse assertions.
  The [direct-output audit](../meh-docs/audits/mld-direct-output-2026-11-06.md)
  also reproduces the driver integration's unchanged-warm-build linker invocation
  on both unchanged writer and candidate after `-Z` support. Keep that assertion
  intact and distinguish it from the successful external CLI self-hosting.
- **Handle LLVM/ThreadSanitizer unwind inputs:** the descriptor fixture's
  explicit mld link rejects CIE augmentation `zPLR` with both baseline and
  candidate providers. The bounded-input audit retains both failures and the
  successful Apple-linked instrumented run; preserve diagnostics while adding
  support separately.
- **Reconcile native runtime callback exports:** the full runtime ABI group
  reports four LLVM-only `.dealloc.finish` symbols on both accepted baseline and
  callable-leaf candidate. Preserve its export-parity assertion; actual private
  C ABI and concurrent retain controls pass. See the
  [callable-leaf audit](../meh-docs/audits/mld-callable-runtime-leaves-2026-11-06.md).
- **Diagnose LLVM mixed-ownership function values:** the native group passes,
  but the LLVM executable raises a bus error on baseline and candidate. Keep
  the failing assertion and frozen evidence in the callable-leaf audit.
- **Preserve borrowed list field arguments across LLVM callbacks:** a callback
  replaces the field before an explicitly borrowing free function reads its
  list parameter. Native passes; accepted and candidate LLVM fail the same
  assertion. Keep the [frozen reproducer and logs](../meh-docs/audits/mld-borrowed-list-read-trial-2026-11-07.md)
  and the separate consuming-call and implicit-method controls intact.
- **Prove addend targets before narrowing retention:** conservative addends
  retain all eligible selected atoms and explain the small programme's extra
  code. Require a cross-contribution pointer-arithmetic proof before changing
  those decisions; keep this separate from representation optimisations.

### Compression

- **Profile gzip after fanout and mld:** measure compression and decompression
  throughput, allocations and memory with matching current builds before
  choosing further changes.

### Memory side-task

- **Measure allocation sizes, types and lifetimes at the live peak:** the
  [payload probe](../meh-docs/audits/memory-live-payload-2026-11-07.md)
  splits 610.2 MiB compiler-check capacity into 373.5 MiB payload, 112.6 MiB headers
  and 124.2 MiB rounding across 7.4 million live allocations. Rank fewer live
  objects, earlier intermediate release and additional aligned size classes
  from requested-size and object-type distributions before changing layouts.
  The linker has 127.0 MiB payload within 170.6 MiB live capacity. Only 1.2 MiB
  compiler capacity is reusable at its live peak, versus 17.5 MiB for the linker.
  These capacities are not exact RSS decompositions; large free lists at
  shutdown do not explain the preceding compiler peak.
  Locate the full native-build peak separately: later control self-builds report
  about 3.17 GiB maximum RSS, versus roughly 622 MiB for checking. The existing
  payload decomposition does not cover that full-build peak. Identify its
  phase before attributing it to instruction objects or allocator caches.
  The target system has 2 GB.
  Performance trials may use up to 10 MB additional peak RSS, as authorised by
  the user. Preserve public ownership and mutations between calls; measure memory
  improvements independently of release timing acceptance.

## Compiler and dependency audit

- Base LLVM standard-library implementation linkage on the selected source
  root rather than the literal `/stdlib/` path component. Renaming an isolated
  stdlib snapshot retains otherwise unused implementations and enlarges Linux
  mld. Preserve the matched-path timing and output controls in the
  [SHA/linker audit](../meh-docs/audits/mld-sha256-2026-11-09.md).

- Reconcile unused `meh_profile_install` and `meh_profile_disable` declarations
  with the non-debug IR anonymisation assertion. The assertion fails identically
  before and after the owned-assembly dependency fix; retain its strict check
  and the [SHA/linker audit](../meh-docs/audits/mld-sha256-2026-11-09.md) evidence.

- Repair LLVM's undefined final-index IR after body-step loops and its signed
  affine wrapping failure for `i + INT64_MAX`. Keep the independent native
  oracles and unchanged optimisation controls from the
  [scalar audit](../meh-docs/audits/amd64-scalar-2026-11-08.md).

- Diagnose native self-build sensitivity to the first source file's imports and
  the auxiliary LLVM self-build's aggregate/pointer mismatch. Preserve the
  established source order meanwhile; see the
  [scalar pipeline build observations](../meh-docs/audits/amd64-scalar-pipeline-2026-11-05.md#build-observations).

- Diagnose or declare managed runtime references in plain freestanding LLVM IR;
  unreachable string locals currently produce undeclared `strRelease` calls.
- **Extend mapped-image cache identity to other hosts:** support targets beyond
  native Darwin/ARM64; keep tools with unestablished runtime inputs non-cacheable.
