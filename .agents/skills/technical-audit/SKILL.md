---
name: technical-audit
description: >-
  Perform a strict, high-signal technical audit of the Meh compiler, codegen,
  or runtime focusing exclusively on correctness, soundness, memory safety,
  and cross-pass invariants.
---

# Technical Audit Procedure

## Strict Exclusions
- Do NOT report code style, naming, formatting, or file-length suggestions.
- Do NOT report structural refactors (e.g., `if/else` to `match`, grouping tests).
- Do NOT give generic advice without citing a specific broken code path.
- If a file has no real bugs after reading it in full, state that it is clean.

## Target Scope
1. **Frontend & Sema:** Unchecked recursion, broken error-recovery AST/symbol state, type soundness (coercions, signedness, truncation, generics).
2. **IR, Opt & Codegen:** Lowering bugs, ABI/layout mismatches, unguarded overflow/div-by-zero/shift UB, unsafe optimizations.
3. **Runtime & Stdlib:** UAF, double-free, leaks on error paths, integer overflows in allocation/doubling, nil-deref and bounds gaps.
4. **Cross-Pass & Cross-Target Invariants:** Assumptions in codegen/runtime not enforced by parser/sema, including platform-specific source variants (`*_windows_*.meh`, `*_linux_*.meh`, `*_freebsd_*.meh`, `*_darwin_*.meh`), optional-provider symbol/export boundaries (`libmeh_net`, `libmeh_script`, etc.), and AMD64/Windows ABI bridge or cancellation-leaf guards across both `verifyRuntime` and non-runtime builds.

## Mandatory Output Format
For each finding:
- **Location:** Exact `file:line` and function name.
- **Severity:** Critical / High / Medium (skip Low/Nit).
- **Mechanism & Trigger:** Exact code path or minimal Meh snippet.
- **Impact:** Crash, miscompilation, memory corruption, hang, or leak.
- **Fix:** Concrete, minimal fix.

End every report with a **Coverage Log** listing every file read in full and any files skipped or skimmed (and why).
