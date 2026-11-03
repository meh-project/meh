# Structured ARM64 object output

`@inc arm64obj` builds native macOS ARM64 objects from structured instructions,
labels, data and expressions. `Encode` runs no assembler or linker and parses
no assembly text. `BuildObject` exposes the resulting `macho.Object` for another
consumer. Layout and reference resolution live here, outside the ARM64 encoder.

A `Program` contains `OutputSection` records and native symbol declarations.
Append operations with `Instruction`, `Data`, `Label`, `Align`, `Reserve` and
`Address`. Instruction operands are `arm64.Instruction`; an optional `Expression`
names its target and signed byte addend. GOT/TLVP flavours remain explicit.
Address data supports 4/8-byte references and symbol differences. Raw constant
bytes retain their exact representation.

Section-symbol declarations use zero `section`/`value`; labels supply those
values during layout. Labels without declarations are temporary and produce
no nlist entries or dead-stripping boundaries. References to such labels use
their containing atom's symbol where a relocation is needed. Debug addresses
use local section relocations and the Mach-O writer's actual section bases.
Native symbol descriptors, including alternate-entry binding, are preserved.

Branches, ADR/literal references and differences within one atom can resolve
locally. References between atoms retain relocations so dead stripping and
linker placement remain correct. Short branches or ADR/literal references that
cannot be represented return an error for the producer's relaxation policy;
this layer does not silently expand code or choose scratch registers.

Alignment pads with zeros. Code producers select explicit padding instructions
when another policy is needed. Zero-fill sections accept labels, alignment and
reserve operations without allocating their virtual extent as file bytes.
Instruction positions remain four-byte aligned. Output limits and arithmetic
overflow are checked before encoding, and inputs remain unchanged.

`Program.features` selects explicit ARM64 optional features; generic baseline
is the default. Deployment metadata defaults to macOS 11.0, unspecified SDK
and subsections via symbols, matching the native writer. The compiler supplies
its selected deployment target instead, currently defaulting to macOS 15.0.

Run the shared controls on native macOS ARM64:

```sh
sh tests/object/macho_relocations_test.sh /path/to/mehc tests/object/arm64_output.meh
```

Both compiler backends are checked against Apple/LLVM assembler records and
Apple ld/LLD execution, including archives, dylibs, GOT, TLS and signed addends.
Layout tests additionally cover local fixups, atom retention, alternate entries,
range/width/feature failures, overflow, large virtual extents and determinism.
`FormatDataSection` formats regular/debug data fragments, module-init pointer sections
and regular sections marked `no_dead_strip` for consumers still using
assembly. It uses the same typed operations, retains symbolic references and
explicit zero padding, and quotes/escapes symbol names. Section names must be
assembly identifiers of at most 16 bytes. Instructions, other section flags,
unsupported expressions and control characters in names produce errors. The
caller owns symbol declarations. This fragment formatter does not parse assembly.
It also accepts the exact coalesced `__eh_frame` attribute combination
`no_toc+strip_static_syms+live_support` (`0x6800000b`).
`FormatSectionDeclaration` formats local, external and weak section binding from
`macho.Symbol` declarations. It rejects other kinds, assigned values and special
attributes until their directives are supported, rather than losing metadata.

`FormatInstruction(item, features)` formats a typed instruction with an optional
symbolic operand for Darwin assembly consumers. It retains branch, ADR/literal,
page, GOT and TLVP references and signed byte addends, and quotes symbol names.
Symbolic immediate fields must be zero; CPU feature checks and native operand
validation still apply. GOT/TLVP references require ADRP or LDR X page forms
without addends. The result has no indentation or trailing newline. This
adapter chooses no layout, relaxation or scratch registers; object construction
continues to diagnose unrepresentable references and relocation addends.

`FormatCodeItem(item, features)` accepts the same instructions and quoted label
definitions. It rejects data and layout operations, and also returns no
indentation or trailing newline.

```sh
sh tests/object/arm64_data_format_test.sh /path/to/mehc
sh tests/object/arm64_instruction_format_test.sh /path/to/mehc
sh tests/object/arm64_metadata_test.sh /path/to/mehc
```

The controls compare native bytes and relocation records with both assemblers,
including every byte value, escaped symbols, alignment, reserve, signed addends,
subtractor pairs and GOT data. Metadata controls additionally check section flags,
constructor execution before `main` and descriptor retention under dead stripping
with Apple ld and LLD. The compiler's constants, mutable globals, dispatch tables,
embedded assets, startup/ABI metadata and DWARF compile-unit/subprogram records
use typed data in native primary objects. Global declarations retain typed
`macho.Symbol` binding too. These formatters provide optional assembly views;
ordinary compiler object output consumes the structured model directly.
The compiler's DWARF 4 line tables also use typed data and symbolic row/end
addresses, including separate function sequences. Native compact-unwind and
EH-frame data retain the prologue's CFA transitions through symbolic addresses.
Instruction producers and machine passes retain structured instructions and
symbolic expressions through object encoding. Typed constant, stack/frame,
global-address and library ABI startup helpers use the same representation.
Optional assembly sidecars format those instructions separately. Focused
byte/relocation controls are:

```sh
sh tests/toolchain/arm64_global_addresses_test.sh /path/to/mehc
sh tests/toolchain/arm64_library_identity_test.sh /path/to/mehc stdlib
sh tests/toolchain/arm64_unwind_test.sh /path/to/mehc stdlib
```
