# Structured AMD64 object output

`@inc amd64obj` constructs native x86_64 Mach-O and ELF64 objects from typed instructions,
labels, data, alignment, reserve operations and symbolic expressions. `Encode`
runs no assembler or linker and parses no assembly text. `BuildObject` returns
the corresponding validated `macho.Object`. `EncodeELF` and `BuildELFObject` use
native ELF metadata and the same instruction layout. Compiler lowering is not
yet wired to this module.

## Mach-O

The interface follows `arm64obj`: append `OutputSection` records to a `Program`,
declare native `macho.Symbol` records, and append `Instruction`, `Data`, `Label`,
`Align`, `Reserve` and `Address` operations to each section. Section declarations
have zero section/value fields; matching labels supply those values. Undefined,
common, absolute and indirect symbols retain their native meaning. Constructors
retain inputs for validation; object construction does not modify them.

Instructions carry `amd64.Instruction` operands. A symbolic instruction also
carries an `Expression(symbol, signedAddend)` and must have a zero encoded
displacement. The expression's direct/GOT/TLVP flavour is explicit. Instructions
without expressions retain their original numeric displacements and widths.

Symbolic JMP/Jcc start short and widen monotonically until layout stabilises,
including any changed alignment padding. Eligible references stay short only
inside one atom in one section and within signed byte range. References between
atoms, between sections or to external symbols use disp32 relocations. CALL
always uses disp32. Widening preserves conditions and does not choose scratch
registers or invent longer instruction sequences. Displacements use the end of
the selected instruction; arithmetic overflow and unrepresentable references
produce errors. The policy guarantees valid monotonic layout, not globally
minimal size after alignment changes.

Declared non-alternate section labels delimit atoms when subsections-via-symbols
is enabled. Temporary labels do not create symbols or atom boundaries; their
cross-atom references retain dependencies on a declared anchor plus an offset.
Unanchored temporary targets use section relocations and the writer's actual
virtual section bases. Alternate entries share their enclosing atom. Without
subsections-via-symbols, each section is one atom. Direct RIP-relative operands
inside the same atom resolve locally too.

RIP-relative 64-bit MOV loads support GOT/TLVP, and LEA supports GOT. These
flavours require zero addends and zero anchor offsets. Direct RIP references
retain signed addends; -1/-2/-4 select the native SIGNED_1/2/4 relocation kinds
without changing their in-place values. Data `Address` operations support
four/eight-byte direct references and differences, plus four-byte PC-relative
GOT references without addends. Differences inside one atom resolve locally;
other differences retain SUBTRACTOR/UNSIGNED pairs. Debug addresses use local
section relocations. Unsupported flavour/operand combinations fail explicitly.

Alignment pads with zeros; code producers choose explicit padding instructions
when needed. Zero-fill sections accept labels, alignment and reserve operations,
retaining large virtual extents without allocating their bytes. Aggregate file
extents, counts, feature selection and all container fields are validated.
Deployment defaults to macOS 11.0, unspecified SDK and subsections via symbols;
producers may set the corresponding `Program` fields explicitly.

Run the controls on macOS with Rosetta and explicitly selected independent tools:

```sh
AMD64_TEST_LLVM_MC=/path/to/llvm-mc \
AMD64_TEST_READOBJ=/path/to/llvm-readobj \
AMD64_TEST_LLD=/path/to/ld64.lld \
  sh tests/object/amd64_output_test.sh /path/to/mehc
```

Both host compiler backends check displacement boundaries and all conditions,
backward/forward branches, cascading widening, alignment changes, CALL and
numeric-width policy, atom retention, alternate entries, temporary anchors,
large virtual extents, malformed input, overflow, determinism and input
immutability. Apple Clang/LLVM MC independently check meaningful section bytes,
symbols and all ten native relocation kinds. Apple ld/LLD execute Rosetta
fixtures covering calls, local references, GOT/TLS, signed addends, dead
stripping, weak/private symbols, archives and dylibs. This does not establish
physical Intel or full Meh amd64 runtime/ABI acceptance.

## ELF64

`ELFProgram` contains `ELFOutputSection` records and `ELFDeclaration` symbols.
Sections carry native ELF names, types, flags, alignment exponents and entry
sizes, plus the same typed item lists. Names may exceed Mach-O's 16-byte limit.
`osABI` and `abiVersion` retain the producer's target policy; zero is the default.
No Mach-O section attributes or symbol descriptors are translated into ELF.

An `ELFDeclaration(nativeSymbol, defined)` preserves an `elfobj.Symbol`'s binding,
type, visibility and size. Defined declarations require zero input section/value
and bind their names to labels; layout supplies the actual section and offset.
Other declarations retain undefined, absolute, common or explicit local section
symbol fields. Named declarations must be unique. Temporary label references
use native local section symbols, synthesised when needed, with their byte
offsets in explicit RELA addends. Inputs remain unchanged.

Sections are independent layout units. Direct references inside one section can
resolve for temporary/local symbols and strong non-default-visible definitions.
Default-visible global and all weak definitions retain relocations, including
weak definitions with hidden visibility, so linking can replace or interpose
them. Branch relaxation uses these binding rules and the shared monotonic layout.

Direct external branches use PLT32 for global/weak symbols and PC32 for locals.
RIP-relative direct operands use PC32. `PLT` explicitly selects a disp32 branch.
`GOT` selects GOTPCREL without relaxation; it supports 64-bit RIP-relative MOV
loads/LEA and four-byte data references. `GOTRelaxed` permits only 64-bit RIP MOV
loads with zero source addend and emits REX_GOTPCRELX, allowing compatible
linkers to relax the reference. All modified references require declared names.

`GOTTPOFF` supports initial-exec TLS offset loads and four-byte data references.
`TPOFF`/`DTPOFF` support four/eight-byte TLS data offsets; TLS references require
native TLS symbol declarations. Darwin's `TLVP`, general/local-dynamic TLS and
other unimplemented forms are explicit errors. These supported reference records
do not establish complete TLS code lowering or target runtime acceptance.

Instruction RELA addends account for the distance from the field to instruction
end, leaving encoded fields zero. Data references use native ELF field origins:
four/eight-byte direct addresses select unsigned absolute relocations, while
GOT/GOTTPOFF data references are PC-relative to the field address. Signed addends
retain all 64 bits, with overflow checked after combining temporary offsets and
PC bias. Final address/displacement range checks belong to the target linker.

Differences between non-interposable labels in one section resolve locally.
Other differences are representable as PC32/PC64 when the subtracted label is
non-interposable and lies in the field's section. General two-symbol differences
are rejected; ELF emission does not translate Mach-O subtractor pairs.

`BuildELFObject` validates the complete `elfobj.Object` without allocating encoded
file bytes. `EncodeELF` serialises it directly through the native ELF64 writer.
Zero-fill, debug/unwind bytes, symbol visibility, merge/string entry sizes and
target ABI fields retain their native representation. Unsupported metadata is
rejected by the ELF writer.

```sh
ELF_TEST_LLVM_MC=/path/to/llvm-mc \
ELF_TEST_READOBJ=/path/to/llvm-readobj \
ELF_TEST_LLD=/path/to/ld.lld \
ELF_TEST_AR=/path/to/llvm-ar \
  sh tests/object/amd64_elf_output_test.sh /path/to/mehc
```

Controls compare sections, symbols, explicit RELA addends and relocation targets
with Apple Clang and LLVM MC. LLD partial/final/shared links and archives prove
weak replacement, dynamic interposition and section garbage collection through
independent linked-record/code assertions. Unit checks cover binding/visibility,
cross-section references, signed arithmetic, long section names, target ABI
identity, large virtual extents, malformed metadata and deterministic output.
The running producer emits identical objects with an empty tool path. Both host
compiler backends and the existing Mach-O controls are checked. Linux/BSD and
physical Intel execution remain outstanding; cross-link checks are not execution
acceptance or full compiler LLVM-free cold-build acceptance.
