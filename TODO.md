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
