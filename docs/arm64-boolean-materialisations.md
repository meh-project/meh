# Native ARM64 Boolean materialisations

The native backend removes the final `cset x0, ne` from adjacent canonical
Boolean producer / `cmp x0, #0` / `cset x0, ne` triples. It retains the comparison
and its NZCV flags. Producers are valid 64-bit `cset` aliases or unshifted
`movz x0, #0/#1`. Matching uses the original stream, including overlapping
chains, without mutating shared instructions.

Deployment is limited to the ordinary `runtime.coroWorkerLoop` function after
machine optimisation, under the existing release policy. Unsafe, naked, debug,
profiling and sanitised functions are excluded. Existing bounded CFG decoding
rejects unsupported control flow, duplicate labels and unresolved targets;
instruction validation still reports malformed operands. Comparison removal,
value propagation, slot reuse and scheduler changes remain deferred.

## Scope decision

The first candidate applied the pass throughout the coroutine-enabled runtime
provider and removed 518 instructions. Although correctness checks passed, its
mass workload consistently used 16 KiB more peak RSS at every worker count.
Twenty-one additional alternating pairs confirmed the increase, so that scope
was rejected. Restricting deployment to the worker loop removes twelve
instructions; a fresh 21-pair mass screen at each worker count has identical
control/candidate RSS.

## Provenance and generated work

The unchanged source control is `08cefd737057cd3643e0507fd50b0a6e19fb9087`.
The pass and tests are in `9d53f20`; the worker-loop restriction is `bc6aa91`.
A control compiler was built before editing. The installed compiler and existing
providers were preserved and their SHA-256 hashes checked again after
verification. The historical installed benchmark log was left untouched.

Fresh matching control/candidate runtime objects contain 1,032 functions.
Only `coroWorkerLoop` changes: 425 instructions become 413, reducing runtime
text from 745,984 to 745,936 bytes. This source control has twelve candidates;
the older installed compiler in the planning baseline had nine.

All other operations and stack accesses, including outgoing arguments and growth
reservations, are preserved; branch targets map to the same retained instructions.
Both constant sections and the data section are
byte-identical in matching build contexts, preserving frame/root and cancellation
records. Relocation kinds and targets also match.

## Verification

The complete native/LLVM ARM64 reference suite retains its 600-second LLVM build
timeout. Independent Apple/LLVM assembler controls and executable value and
flag-consumer checks cover all fourteen accepted `cset` conditions, both Boolean
literals, overlapping chains, rejection/fallbacks, malformed operands, source
immutability and idempotence.

The general rewrite passed context ABI and ARM64/x86-64 migration, coroutine
integer/floating/nested arguments, stack preservation/growth, cancellation frame
pressure, migrated ownership/roots, scope-pop lifetime negative controls,
channel cancellation ownership/cleanup, scalar channel/select/range and zero-leak
checks, including native/LLVM normal and available address/thread-sanitised
configurations. Cache identity passed forty checks and zero leaks per backend.

After restricting deployment, repeat checks cover the complete native/LLVM
reference suite, argument transport and scope lifetime, native migrated frame
ownership, channel cancellation/cleanup and select/range. Sanitised generation
and LLVM lowering are unaffected by the restriction.

The final three-generation self-hosting gate rebuilt static providers and passed
in 91, 92 and 92 seconds (275 seconds total). Normalised generations two and
three share SHA-256
`48a188c1b14a7dca27bb0ad06bf63b3abb89504b070d0847f8c7a44b925fde81`.

## Performance acceptance

Used the existing `meh-bench/coro/backends.sh` runner with a temporary gate that
finished every build and correctness check before measurement. Fresh control
native, candidate native and candidate LLVM builds use balanced optimisation,
unchanged workloads, default arenas and 1/2/4/10 dynamic workers.

The initial matrix has eleven alternating samples per variant/configuration.
Apparent timing or memory increases received 21 additional native/control pairs
in nineteen configurations; four variable-RSS configurations received another
41 pairs. The final matrix contains 2,182 timed executions. No confirmation
established an increase in elapsed time or RSS with a 95% paired-bootstrap
interval wholly above unity (10,000 resamples).

Combined median paired candidate/control time ratios follow. Each cell uses
11, 32 or 73 pairs; lower is faster. These measurements support neutral timings
and an instruction reduction, without a speed-up claim.

| Workload | 1 worker | 2 workers | 4 workers | 10 workers |
|---|---:|---:|---:|---:|
| spawnwarm | 0.997 | 0.962 | 1.006 | 0.995 |
| fanout | 0.991 | 0.996 | 1.001 | 1.006 |
| mass | 1.005 | 0.993 | 1.004 | 1.000 |
| pingpong | 0.995 | 0.995 | 0.996 | 0.998 |
| select | 1.001 | 0.997 | 1.005 | 1.001 |
| depth | 0.996 | 0.997 | 1.000 | 0.985 |
| spawnburst | 1.002 | 1.001 | 1.000 | 1.000 |
| spawnlocal | 0.999 | 1.002 | 1.003 | 1.003 |

Median RSS matches exactly outside variable multiworker fanout and spawnwarm;
their additional paired checks did not confirm growth. Individual
peak-RSS outliers remain in the raw results, including fanout's 2.71% increase
at ten workers across the combined samples.

## Evidence

Temporary evidence is retained in `/tmp/meh-bool.47Zl9L`:

- `source.sha256`, `compiler.sha256`, `providers.sha256` and
  `providers.verify-final.log`: original provenance and unchanged providers.
- `narrow-benchmark/`: fresh build commands, source/compiler/provider hashes,
  original samples, per-variant medians, p95, peak RSS and logs.
- `narrow-confirmation/` and `narrow-memory-confirmation/`: additional raw pairs.
- `narrow-combined/`: all final samples, paired ratios and 96 rows of per-variant
  sample counts, medians, p95 and peak RSS.
- `narrow-reference.log`, `narrow-regressions.log`, `narrow-selfhost/`, section
  hashes and disassembly/relocation checks: correctness and layout evidence.
- `benchmark/` and `confirmation/`: the rejected wider candidate's measurements.
