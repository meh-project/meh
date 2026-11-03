# TODO

This file lists work still to be done. Remove finished items and trim partial
items to their remaining work.

Deferred ideas are in the [wish list](docs/wishlist.md).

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
  Start with the three dead comparisons and nine further materialisation
  candidates in the [follow-up](../meh-docs/audits/coroutine-optimisation-follow-up-2026-11-04.md);
  re-establish their proofs on structured instructions and CFG labels.
  Prove canonical values and dead NZCV flags before removing comparisons.
  Keep live-range splitting and argument-staging changes as separate experiments;
  general incoming-stack arguments, native-stack allocation and runtime arena
  changes remain deferred. Broader recovery acceptance is still outstanding.
- Complete the remaining cache acceptance checks against the final candidate.
- Refresh and verify the isolated installation with matching native shared
  providers after final compiler changes. Keep the user's installation untouched.

## Performance follow-up

On demand after functional acceptance; these investigations do not add release
gates.

After native object emission is complete, profile representative workloads
before selecting further optimisations. Measure compiler, runtime-library and
standard-library build costs separately. Compare generated programme runtime
and binary size with LLVM where relevant.

### Coroutine fanout

- **Close the remaining fanout performance gap:** measure current matched
  workloads, migration, allocation, registry and individual locks before
  choosing further arena or scheduler changes.
- **Extend direct-call argument transport:** measure allocator, registry and
  queue costs before extending the direct-call fast path to other arities or
  ownership classes. Preserve descriptor layout, wrapper frames and lifecycle
  publication; validate the entry on Linux when available.
- **Reduce shared lifecycle-lock contention:** measure contention and hold time
  at individual acquisition sites before changing synchronisation. The
  [private-copy diagnostics](../meh-docs/audits/coroutine-optimisation-follow-up-2026-11-04.md)
  put over 99% of ten-worker fanout spin polls on the lifecycle state lock.
  Preserve joining, cancellation, completion, startup and creation-failure guarantees.
- **Evaluate scope block reuse:** investigate a cache policy that improves
  matched workloads without multiworker regressions. Preserve scope-pop
  lifetime, ownership and cache-drain checks.
- **Separate ID overhead from scoped scheduling in benchmarks:** compare
  equivalent task patterns when measuring registry overhead. Account for
  lexical-scope joining in bare `co` workloads.

## Compiler and dependency audit

- **Reduce temporary lists in Boolean analysis:** test direct item/instruction
  locals in place of the three-item list at each scanned position. Establish a
  compiler allocation or timing benefit and preserve identical generated code.
- **Extend mapped-image cache identity to other hosts:** support targets beyond
  native Darwin/ARM64; keep tools with unestablished runtime inputs non-cacheable.
