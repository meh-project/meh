# TODO

This file lists work still to be done. Remove finished items and trim partial
items to their remaining work.

Deferred ideas are in the [wish list](docs/wishlist.md).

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

- **Improve shared byte-copy throughput:** the
  [byte audit](../meh-docs/audits/mld-byte-operations-2026-11-06.md) measures a
  19.5 MB native copy at 5.57 ms aligned and 18.19 ms with mismatched alignment,
  versus about 0.4–0.46 ms for native memmove. Trial baseline A64 paired
  general-register loads/stores and unrolled blocks without CPU dispatch;
  retain exact tails, overlap, small-copy and freestanding semantics. Validate
  native/LLVM guarded memory, views and compiler workloads as well as mld.
  The [standalone mover trial](../meh-docs/audits/mld-paired-copy-trial-2026-11-06.md)
  fails compiler type-check timing. The
  [combined constructor trial](../meh-docs/audits/mld-required-copies-trial-2026-11-06.md)
  improves timing but increases static linker RSS by 16 KiB; the
  [strNew-only trial](../meh-docs/audits/mld-strnew-copy-trial-2026-11-06.md)
  increases shared linker RSS by 16 KiB. Trial indexed addressing to reduce
  pointer-update instructions before repeating full acceptance.
- **Remove unnecessary copying before widening it:** reuse Darwin archive-index
  string-table slices within one parse; investigate signing page hashes over
  bounded ranges, owned image/signing buffers and owned input views. Preserve
  public input independence, backing-storage lifetimes and first-error order.
  Keep these trials separate from primitive changes and retention decisions.
- **Reduce fixed-width decoding and relocation overhead:** the byte audit counts
  2.21 million numeric reads over 8.4 MB; decoding takes about 308 ms including
  allocation and validation. Separate those costs before choosing a reader
  change. Relocation application remains about 335 ms in the preceding coarse
  profile. Keep endian, alignment, bounds, diagnostics and interpreter behaviour.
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

- **Extend mapped-image cache identity to other hosts:** support targets beyond
  native Darwin/ARM64; keep tools with unestablished runtime inputs non-cacheable.
