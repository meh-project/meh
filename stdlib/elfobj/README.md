# ELF64 relocatable objects

`@inc elfobj` writes bounded little-endian ELF64 `ET_REL` objects directly from
sections, symbols and RELA records. `EncodeAMD64` and `EncodeARM64` select x86_64
and AArch64; their `Limit` counterparts bound output bytes before allocation.
No assembler, linker, LLVM library or assembly parser is used by the writer.
This module is not yet connected to compiler lowering or provider generation.
Structured amd64 producers use it through
[`amd64obj.EncodeELF`](../amd64obj/README.md). `ValidateAMD64` checks native
records and layout without allocating encoded file bytes.

`Object` retains OS ABI/version policy. Section ordinals start at one.
`Section` retains native flags, alignment exponents, entry size and exact bytes.
NOBITS sections use `size` and consume no file bytes or alignment padding,
including large virtual extents. Supported input types are PROGBITS, NOBITS,
NOTE, INIT_ARRAY, FINI_ARRAY, PREINIT_ARRAY and x86_64 UNWIND. Debug, unwind,
merge/string and TLS sections retain their bytes and attributes. Group,
link-order, compressed and other unsupported section metadata is rejected.

`Symbol` retains binding (local/global/weak), type, visibility (0..3), unsigned
value/size and section ordinal. Undefined, absolute and common sections are
explicit constants; common values are power-of-two alignments. Section symbols
may have empty names and file symbols are local/absolute. Defined extents and
TLS section requirements are checked. GNU IFUNC and extended indexes are not
implemented. Symbols are stably grouped after the mandatory null entry, with
all relocation indexes remapped from the original input list.

`Relocation` uses a section-relative offset, architecture-specific type,
zero-based input symbol index and signed 64-bit addend. The writer emits RELA,
retaining section bytes independently of addends. The initial relocation subset
covers ordinary absolute/PC-relative data, x86_64 PLT/GOT and TLS references,
and AArch64 branch/address/page, scaled low offsets, GOT and common TLS forms.
Constants in `relocations.meh` name the supported producer forms; unsupported
relocation types fail. The container checks field extents and AArch64 instruction
alignment; instruction production and architectural bit fixups belong elsewhere.
Dynamic-image relocations and linking are outside this writer.

The writer generates `.symtab`, `.strtab`, `.shstrtab` and `.rela<section>`
sections with the required links, target sections, entry sizes and local symbol
boundary. Names conflicting with generated tables are rejected. Output is
deterministic and inputs are not modified. The default file limit is 256 MiB;
section counts are bounded so no extended section indexes are needed.

Run independent cross-object controls on macOS:

```sh
ELF_TEST_LLVM_MC=/path/to/llvm-mc \
ELF_TEST_READOBJ=/path/to/llvm-readobj \
ELF_TEST_LLD=/path/to/ld.lld \
  sh tests/object/elf_writer_test.sh /path/to/mehc
```

Controls import Apple Clang/LLVM MC objects and C-produced debug/unwind objects
for both architectures into the public model, then compare emitted sections,
symbols, relocation fields and signed addends with the independent originals.
LLVM readobj inspects emitted objects and LLD performs relocatable links.
Validation covers malformed records, index remapping, OS ABI policy, output
limits, signed addend extremes and large NOBITS extents. These are object-format
controls; matching Linux/BSD linking and execution remain outstanding gates.
