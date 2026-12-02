# TODO — mas multi-architecture assembler

## Summary

Build `mas` in Meh as a standalone, uncomplicated, drop-in multi-architecture assembler for AArch64 (`arm64`) and x86-64 (`amd64`), initially hosted on macOS Apple Silicon. Produce relocatable Mach-O, ELF, COFF and POOKA objects as selected by the target.

Support standard LLVM/GNU/Apple-style assembly (and Intel/AT&T x86-64 syntax as needed), including macros, privileged architectural instructions, debug information and unwind directives, so `mas` can stand in cleanly for a host toolchain's assembler without unnecessary complexity. Extend the existing shared [`arm64` architecture module](../../../meh-docs/components/stdlib/arm64/README.md) and `amd64` architecture module for the remaining assembler instruction forms and integrate them with `mas` and `mob`. Native Ennui hosting remains a later stage.

## Shared architecture modules

- Keep additional instruction definitions, operand validation, encoding, decoding, formatting and architecture fixup semantics in the existing `arm64` and `amd64` modules.
- **ARM64 / Cortex-A76 considerations:**
  - Support generic ARM64 alongside explicit `apple-m1` and `cortex-a76` feature policies. Keep CPU selection separate from assembly dialect and object format.
  - Enforce Cortex-A76's ARMv8.2-A baseline (LSE atomics, RDMA, DotProd, RCPC, optional Crypto/FP16) and reject post-v8.2 extensions (BTI, PAUTH, SVE, MTE, Apple-specific instructions/system registers) when targeting `cortex-a76`.
  - Account for Cortex-A76 microarchitectural and alignment details where directives or literal-pool placement apply (e.g. 64-byte cache-line / fetch-block alignment, branch-target alignment, and Raspberry Pi 5 / Ennui privileged system registers).
- **AMD64 considerations:**
  - Support baseline x86-64 (`x86-64`, `x86-64-v2`, `x86-64-v3`) with explicit CPU/feature gating (SSE2 baseline, SSE4.2/POPCNT, AVX/AVX2/BMI/FMA) and variable-length instruction relaxation (short vs near branches, RIP-relative addressing, REX/VEX prefixes).
  - Emit target-appropriate relocations for ELF (`linux/amd64`), Mach-O (`darwin/amd64`), COFF (`windows/amd64`) and POOKA (`ennui/amd64`).
- Keep parsing, macros and source diagnostics in `mas`; lowering, register allocation and high-level optimisation in `mehc`; inspection and disassembly in `mob`; section placement, symbol resolution and relocations in `mld`.
- Let Mach-O, ELF, COFF and POOKA writers translate architecture relocation semantics into their own records. The architecture modules must not depend on those containers.
- Separate single-instruction encoding from layout and fixup resolution. Report out-of-range branches or addresses so the assembler, compiler or linker can relax encodings, arrange veneers or longer sequences, and repeat layout.

## Command and library interfaces

```sh
mas -o example.o example.s
mas -T darwin/arm64 --cpu apple-m1 -o example.o example.s
mas -T ennui/arm64 --cpu cortex-a76 -o example.o example.s
mas -T linux/amd64 --cpu x86-64-v2 -o example.o example.s
mas -T windows/amd64 -o example.o example.s
```

- Default `-T/--target` to the host platform and architecture so `mas -o example.o example.s` works as a drop-in replacement for `as`; accept `darwin/arm64`, `darwin/amd64`, `linux/arm64`, `linux/amd64`, `windows/amd64`, `ennui/arm64` and `ennui/amd64` (as well as common `-arch` / `-target` / `-mcpu=` / `-march=` spellings). The platform selects the object format and platform directive semantics.
- Select the CPU independently through `--cpu` (or `-mcpu=`): `apple-m1` or `cortex-a76` on `arm64`, and `x86-64` / `x86-64-v2` / `x86-64-v3` on `amd64`. Default to `apple-m1` for Darwin ARM64, `cortex-a76` for Ennui/Linux ARM64, and `x86-64` for AMD64; permit any matching-architecture CPU with any platform.
- Accept one source per invocation, with `-` for stdin, `-o/--out` for output, `-g` for debug info, and repeatable `-I` include directories and `-D` symbol definitions. Default output to the source basename plus `.o`, or `a.o` for stdin.
- Provide help and version output. Report errors to stderr with filename, line, column and include/macro expansion context; return non-zero on failure.
- Expose a reusable Meh assembly API taking source text and options and returning object bytes or an error. Keep command-line parsing and output-file handling outside the assembly engine.
- Assemble completely before publishing output. Use a temporary sibling file and rename on success, preserving existing output on failure.

## Implementation phases

1. **Establish the architecture and compatibility inventory.**
   - Replace the greeting scaffold with the assembler command and small modules for parsing, expressions, layout, relocations and object output, consuming the shared `arm64` and `amd64` modules for architecture knowledge.
   - Follow `meh68`'s separation of instruction families and independent encoding fixtures; retain case-sensitive symbols and architecture-specific semantics.
   - Record supported instruction forms, aliases, directives and CPU feature requirements for both AArch64 (`apple-m1`, `cortex-a76`) and x86-64 (`x86-64`..`v3`). Pin reference tool versions using LLVM's processor definitions alongside architectural and hardware documentation.
   - Implement assembly in Meh. LLVM and Apple tools serve as development references, without a runtime dependency.

2. **Implement source processing and layout.**
   - Support conventional comments, quoted identifiers and strings, numeric constants, expressions, named and numeric local labels, forward references and symbol differences.
   - Add includes, macros, conditional assembly and repetition, preserving expansion locations and bounding recursive or excessive expansion.
   - Support section selection, symbol declarations, constants, alignment, scalar/string data, zero-fill and literal pools (including ARM64 `ldr reg, =expression` and `.ltorg`), plus multi-pass relaxation for variable-length AMD64 branches and displacements.
   - Keep platform-specific directive semantics explicit: Darwin section syntax for Mach-O, ELF/COFF section syntax, and conventional section/symbol syntax for POOKA.
   - Preserve relocation expressions through layout. Resolve only references whose values remain valid after linking; diagnose unsupported expressions, overflow and unrepresentable ranges.

3. **Implement encoding and CPU enforcement.**
   - Extend the shared `arm64` and `amd64` modules rather than adding private instruction tables or encoders to `mas`.
   - Cover documented A64 and x86-64 instruction forms supported by the selected CPU: integer, branch, memory, atomic, floating-point, SIMD/vector, supported extensions and architectural system/privileged operations.
   - Validate operand widths, register roles, addressing modes, immediates, shifts, alignment and reserved combinations.
   - Apply feature checks to instructions, aliases, macro expansions, system-register spellings and `.inst` encodings. Source `.arch`, `.cpu` or extension directives cannot exceed the command-line CPU's capabilities.
   - Reject unknown or unsupported instruction encodings. Ordinary data directives remain data; the CPU filter does not certify arbitrary embedded bytes as executable instructions.
   - Include supported privileged operations without claiming they can execute at every exception level. Undocumented Apple instructions and the arm64e object ABI are outside the initial scope.

4. **Implement object writers and debug support.**
   - Use a shared internal section/symbol/fixup model with separate Mach-O, ELF, COFF and POOKA writers.
   - Emit valid little-endian Mach-O, ELF, COFF and POOKA relocatable objects, including conventional sections, bindings, alignment, platform metadata and standard relocations.
   - Write POOKA directly through its shared module and contract, without an intermediate object format.
   - Implement `.file`, `.loc` and conventional `.cfi_*` directives with real line-table and unwind output where supported by the container. For POOKA, emit only contract-defined records or sidecars; diagnose unsupported requests explicitly.
   - Reject unknown directives and unrepresentable format features rather than silently discarding their effects.

5. **Complete the standalone release.**
   - Build through `mehc build` and the existing `mehkfile`.
   - Update the README with examples, CPU defaults, dialect coverage, restrictions and verification commands.
   - Commit each completed, verified phase when implementation is authorised. Follow the repository's versioning policy without assuming a release number.
