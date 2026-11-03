# TODO — mas ARM64 assembler

## Summary

Build `mas` in Meh as a standalone general-purpose AArch64 assembler, initially hosted on macOS Apple Silicon. Produce relocatable Mach-O objects for macOS and POOKA objects for Ennui.

Support LLVM/Apple-style assembly, including macros, privileged architectural instructions, debug information and unwind directives. Extend the existing shared [`arm64` architecture module](../../../meh-docs/components/stdlib/arm64/README.md) for the remaining assembler instruction forms and integrate it with `mas` and `mob`. Native Ennui hosting remains a later stage.

## Prerequisites — standalone assembler implementation remains on hold

- Wait for the required Pi/Ennui compiler support and completion of `../../../meh-docs/formats/pooka.md`. No assembler implementation begins before both prerequisites are satisfied.
- Require a versioned POOKA contract covering sections, alignment, symbols, relocation operations, addends, limits and malformed-input behaviour. Debug/unwind support or its explicit absence must also be settled.
- Consume the shared Meh POOKA module prescribed by that contract. Do not invent a private layout, relocation numbering or an ELF conversion path.
- After these gates open, recheck the compiler, shared object modules and assembly corpus before implementation; current interfaces may change while waiting.
- Extend and independently validate remaining architecture instruction families separately from the standalone assembler prerequisites. The compiler already consumes the shared module.

## Shared architecture module

- Keep additional instruction definitions, operand validation, encoding, decoding, formatting and architecture fixup semantics in the existing `arm64` module.
- Support generic ARM64 and explicit Apple M1+ and Cortex-A76 feature policies. Keep CPU selection separate from assembly dialect and object format.
- Keep parsing, macros and source diagnostics in `mas`; lowering, register allocation and high-level optimisation in `mehc`; inspection and disassembly in `mob`; section placement, symbol resolution and relocations in `mld`.
- Let Mach-O, ELF and POOKA writers translate architecture relocation semantics into their own records. The architecture module must not depend on those containers.
- Separate single-instruction encoding from layout and fixup resolution. Report out-of-range branches or addresses so the assembler, compiler or linker can arrange veneers or longer sequences and repeat layout.
- Test encode/decode round trips modulo canonical aliases and compare encodings independently with Clang or LLVM instruction tools. Follow the module plan for boundary, invalid-input and fixup tests.
- Organise tests by instruction family. Exhaust feasible register, condition, shift and small-immediate fields; cover every immediate boundary and adjacent invalid value. Compare words and disassembly with LLVM and Apple tools; test reserved encodings, malformed operands, CPU restrictions, branch limits, page crossings, alignment and overflow. Complete the remaining family inventory and its verification before extending consumer coverage.

## Command and library interfaces

```sh
mas -T darwin/arm64 --cpu apple-m1 -o example.o example.s
mas -T ennui/arm64 --cpu cortex-a76 -o example.o example.s
```

- Require `-T/--target`; initially accept `darwin/arm64` and `ennui/arm64`. The platform selects the object format and platform directive semantics.
- Select the CPU independently through `--cpu`: `apple-m1` or `cortex-a76`. Default to M1 for Darwin and A76 for Ennui; permit either CPU with either platform.
- Accept one source per invocation, with `-` for stdin, `-o/--out` for output and repeatable `-I` include directories. Default output to the source basename plus `.o`, or `a.o` for stdin.
- Provide help and version output. Report errors to stderr with filename, line, column and include/macro expansion context; return non-zero on failure.
- Expose a reusable Meh assembly API taking source text and options and returning object bytes or an error. Keep command-line parsing and output-file handling outside the assembly engine.
- Assemble completely before publishing output. Use a temporary sibling file and rename on success, preserving existing output on failure.

## Implementation phases

1. **Establish the architecture and compatibility inventory.**
   - Replace the greeting scaffold with the assembler command and small modules for parsing, expressions, layout, relocations and object output, consuming the shared `arm64` module for architecture knowledge.
   - Follow `meh68`’s separation of instruction families and independent encoding fixtures; retain case-sensitive symbols and AArch64-specific semantics.
   - Record supported instruction forms, aliases, directives and CPU feature requirements. Pin reference tool versions and source revisions, using [LLVM’s processor definitions](https://github.com/llvm/llvm-project/blob/main/llvm/lib/Target/AArch64/AArch64Processors.td) alongside architectural and hardware documentation.
   - Implement assembly in Meh. LLVM and Apple tools serve as development references, without a runtime dependency.

2. **Implement source processing and layout.**
   - Support conventional comments, quoted identifiers and strings, numeric constants, expressions, named and numeric local labels, forward references and symbol differences.
   - Add includes, macros, conditional assembly and repetition, preserving expansion locations and bounding recursive or excessive expansion.
   - Support section selection, symbol declarations, constants, alignment, scalar/string data, zero-fill and literal pools, including `ldr reg, =expression` and `.ltorg`.
   - Keep platform-specific directive semantics explicit: Darwin section syntax for Mach-O and agreed conventional section/symbol syntax for POOKA.
   - Preserve relocation expressions through layout. Resolve only references whose values remain valid after linking; diagnose unsupported expressions, overflow and unrepresentable ranges.

3. **Implement encoding and CPU enforcement.**
   - Extend the shared `arm64` module rather than adding private instruction tables or encoders to `mas`.
   - Cover documented A64 instruction forms supported by the selected CPU: integer, branch, memory, atomic, floating-point, Advanced SIMD, supported extensions and architectural system operations.
   - Validate operand widths, register roles, addressing modes, immediates, shifts, alignment and reserved combinations.
   - Apply feature checks to instructions, aliases, macro expansions, system-register spellings and `.inst` encodings. Source `.arch`, `.cpu` or extension directives cannot exceed the command-line CPU’s capabilities.
   - Reject unknown or unsupported instruction encodings. Ordinary data directives remain data; the CPU filter does not certify arbitrary embedded bytes as executable instructions.
   - Include supported privileged operations without claiming they can execute at every exception level. Undocumented Apple instructions and the arm64e object ABI are outside the initial scope.

4. **Implement object writers and debug support.**
   - Use a shared internal section/symbol/fixup model with separate Mach-O and POOKA writers.
   - Emit valid little-endian ARM64 Mach-O relocatable objects, including conventional sections, bindings, alignment, platform metadata and standard relocations. Follow [Apple’s ARM64 relocation definitions](https://github.com/apple-oss-distributions/xnu/blob/main/EXTERNAL_HEADERS/mach-o/arm64/reloc.h), including paired/addend, page, GOT and TLS forms where applicable.
   - Write POOKA directly through its shared module and frozen contract, without an intermediate object format.
   - Implement `.file`, `.loc` and conventional `.cfi_*` directives with real Mach-O line-table and unwind output. For POOKA, emit only contract-defined records or sidecars; diagnose unsupported requests explicitly.
   - Reject unknown directives and unrepresentable format features rather than silently discarding their effects.

5. **Complete the standalone release.**
   - Build through `mehc build` and the existing `mehkfile`.
   - Update the README with examples, CPU defaults, dialect coverage, restrictions and verification commands.
   - Commit each completed, verified phase when implementation is authorised. Follow the repository’s versioning policy without assuming a release number.

## Verification and acceptance

- Maintain literal reference fixtures by instruction family, covering legal forms, aliases, boundary values and adjacent invalid operands. Record LLVM/Apple reference provenance.
- Exercise all four CPU/platform combinations. Confirm identical shared instruction encodings, correct format differences and rejection of instructions beyond the selected CPU.
- Test expressions, labels, macros, includes, conditional assembly, literal pools, layout, relocation addends and malformed input.
- Inspect Mach-O sections, symbols, relocations, debug tables and unwind information with independent tools. Link representative objects with Apple’s linker and run small macOS fixtures.
- Validate POOKA through the shared reader and inspection tool; link cross-object fixtures through the agreed Ennui toolchain once available. Compare instruction bytes with reference assembly independently of the container.
- Assemble representative Meh-generated and Ennui assembly without altering the compiler’s assembler selection. Include debug-enabled Meh output and privileged Ennui sources.
- Test deterministic output, useful diagnostics, bounded expansion and preservation of existing files on every failure path.
- Run surgical Meh test suites and fresh builds throughout implementation. Declare completion only when the compatibility inventory is covered; partial instruction-family milestones are progress, not the finished assembler.
