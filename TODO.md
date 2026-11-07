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

## Coroutine correctness

- Diagnose the Linux/amd64 mixed-argument fixture timeout at 2/4/10 workers.
  The accepted LLVM control passes at one worker but times out after 30 seconds
  at higher counts; the [transport audit](../meh-docs/audits/coroutine-llvm-five-trial-2026-11-04.md)
  records the coverage limit without attributing it to the candidate.
- Preserve parked joins across registry growth. Accepted native/LLVM thread
  builds retain a freed `joinHeads` slot across suspension and crash at the
  first growth. Repair both normal resumption and cancellation; the
  [registry join audit](../meh-docs/audits/coroutine-registry-join-growth-2026-11-04.md)
  records the reproduction and a partial diagnostic repair.
- Release managed arguments when cancellation wins before the coroutine wrapper
  starts. A single-worker control run that spawns, cancels and waits on a class
  argument reports zero destructions and one leaked 8-byte class. Keep managed
  spawn publication unchanged until correctness and timing/RSS gates pass. The
  [captured-spawn trial](../meh-docs/audits/coroutine-capture-cancellation-2026-11-04.md)
  passed correctness but regressed timing and RSS.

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
- Refresh and verify the isolated installation with matching native shared
  providers after final compiler changes. Keep the user's installation untouched.

## Performance follow-up

On demand after functional acceptance; these investigations do not add release
gates.

Prioritise coroutine fanout and mld performance, followed by gzip.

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

- **Reduce channel handoff bookkeeping:** trial the bounded
  [profile-ranked changes](../meh-docs/audits/coroutine-channel-profile-2026-11-04.md):
  coalesce LLVM scalar select storage and share the TLS lookup on the empty
  transfer-cleanup path. Existing eight-byte transfer and two-case select
  specialisations are already active. Require matched timing/RSS acceptance.
- **Plan fanout registration/completion concurrency:** the
  [focused investigation](../meh-docs/audits/coroutine-fanout-focus-2026-11-04.md)
  reproduces negative worker scaling and lifecycle-lock hotspots. Preserve
  handle, join, cancellation and deadlock semantics; keep broader lifecycle
  changes separate from arena and queue policy. The virgin-store trial remains
  ambiguous; singleton scope storage regresses ten-worker execution despite
  reducing allocations. Neither is an accepted baseline.
- **Plan compact or paged registry metadata:** the completed
  [retention matrix](../meh-docs/audits/coroutine-registry-retention-2026-11-04.md)
  retains 56 MiB in seven arrays at one million issued IDs, even with one task
  outstanding. Separate completion history from active-task storage; preserve
  old-ID waits, cancellation and stable parked-join identity. Do not repeat the
  rejected bulk-copy growth trial.
- **Extend direct-call argument transport:** find changes with neutral or better
  dynamic-worker timings before extending other arities or ownership classes.
  The [LLVM five-word trial](../meh-docs/audits/coroutine-llvm-five-trial-2026-11-04.md)
  removes packs and reduces RSS, but remains unpromoted because timing is
  inconclusive. Preserve descriptor layout, wrapper frames and lifecycle
  publication; complete Linux multiworker entry validation.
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

- **Extend mapped-image cache identity to other hosts:** support targets beyond
  native Darwin/ARM64; keep tools with unestablished runtime inputs non-cacheable.
