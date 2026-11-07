# TODO

This file lists work still to be done. Remove finished items and trim partial
items to their remaining work.

Deferred ideas are in the [wish list](docs/wishlist.md).

## Native CPU emission and LLVM independence

- Reconcile the frozen Linux seed's embedded/static callback-export limitation
  with bootstrap fixtures before final self-hosting acceptance.
- Resolve the cold shared-stdlib provider's ambiguous `Object` types before
  accepting fresh shared-provider builds.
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
- Extend bounded amd64 scalar objects with recursive/indirect/foreign calls,
  general argument/result ABIs, aggregates, ownership, cancellation and coroutine
  growth/suspension. Complete runtime/library ABIs.
- Extend structured ARM64 emission to Linux/BSD and existing Ennui/freestanding
  formats, preserving SDK and linker-script contracts without LLVM extraction.
- Integrate native runtime/stdlib providers, foreign sources, archives, metadata,
  cache identities and lazy platform-tool selection. Retain explicit compatible
  tools; isolate LLVM discovery and code generation to WASI after coverage passes.
- Verify fresh/warm caches and isolated installation with LLVM unavailable,
  sanitiser contracts, library/foreign boundaries and three fresh self-hosting
  generations with the established second/third fixpoint comparison.
- Complete local Darwin ARM64/Rosetta acceptance, matching Linux/BSD hosts and
  physical Intel execution. Missing hosts are outstanding gates. Verify WASI and
  LLVM-free POOKA/ENCL separately. Update support/tool documentation and remove
  the wishlist item only after its replacement and acceptance are complete.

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

- **Compiler:** attribute and reduce the native build-cache hit path, which still
  takes about ten seconds for the representative programme despite a verified hit.
  Preserve source, provider, tool, SDK and link-option invalidation contracts.
- **Native ARM64 compiler:** investigate register-copy analysis and ownership
  traffic during function emission, which takes about 46 seconds in the separate
  phase diagnostic. Preserve register effects, liveness and lifetime contracts.
- **Native amd64:** reduce remaining `Sum` zero-initialisation/temporary traffic
  and scalar-call staging after the measured
  [branch cleanup](../meh-docs/audits/amd64-branch-cleanup-2026-11-07.md).
  Extend pure recurrence coverage only with independent full-width and lifetime proofs.
  Preserve public-call interposition, wrapping arithmetic, exact FP and ABI
  controls; keep full-programme lowering coverage separate.
- **Runtime:** investigate ownership and transient allocation costs using native
  profiles and lifetime proofs. Distinguish class counters from list/string
  activity, and acquisition counts from measured contention.
- **Stdlib:** prioritise native JSON marshalling and number conversion, followed
  by measured string, hex, UTF-8, sorting and big-integer costs. Preserve exact
  numerical/output and ownership contracts; validate proposed remedies separately.
- **Correctness and coverage:** resolve shared-provider `Object` ambiguity,
  `completion`'s unqualified `Kind`, native time's unresolved `year` and compound
  field evaluation order. Reconcile INI/OS fixture assumptions and diagnose
  unresolved image and runtime-profiler failures. Retain LLVM-only anomalies as
  reference limitations rather than replacement optimisation tasks.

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

- **Reduce temporary relocation storage in tracing:** the
  [live-state audit](../meh-docs/audits/mld-live-state-2026-11-06.md) measures
  tracing at about 167 ms. Count per-atom relocation-bucket allocations, then
  trial contiguous section-relative ranges with the existing bucket fallback
  for noncontiguous input. Preserve atom/reference order, addend handling and
  first-error precedence; keep scratch data private to each invocation. Retain
  the existing timing/RSS gates. Loading/selection (about 485 ms) and remaining
  relocation application (about 335 ms) are larger subsequent targets.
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
- **Prove addend targets before narrowing retention:** conservative addends
  retain all eligible selected atoms and explain the small programme's extra
  code. Require a cross-contribution pointer-arithmetic proof before changing
  those decisions; keep this separate from representation optimisations.

### Compression

- **Profile gzip after fanout and mld:** measure compression and decompression
  throughput, allocations and memory with matching current builds before
  choosing further changes.

## Compiler and dependency audit

- Diagnose native self-build sensitivity to the first source file's imports and
  the auxiliary LLVM self-build's aggregate/pointer mismatch. Preserve the
  established source order meanwhile; see the
  [scalar pipeline build observations](../meh-docs/audits/amd64-scalar-pipeline-2026-11-05.md#build-observations).

- Diagnose or declare managed runtime references in plain freestanding LLVM IR;
  unreachable string locals currently produce undeclared `strRelease` calls.
- **Extend mapped-image cache identity to other hosts:** support targets beyond
  native Darwin/ARM64; keep tools with unestablished runtime inputs non-cacheable.
