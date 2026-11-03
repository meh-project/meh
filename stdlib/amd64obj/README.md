# Structured AMD64 object output

`@inc amd64obj` constructs native macOS x86_64 objects from typed instructions,
labels, data, alignment, reserve operations and symbolic expressions. `Encode`
runs no assembler or linker and parses no assembly text. `BuildObject` returns
the corresponding validated `macho.Object`. Compiler lowering is not yet wired
to this module; ELF producer integration remains separate work.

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
