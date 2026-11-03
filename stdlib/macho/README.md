# Mach-O relocatable objects

`@inc macho` supplies bounded, deterministic ARM64 and amd64 macOS relocatable-object
writer. It emits `MH_OBJECT`, an unnamed segment, section records, macOS build
version metadata and grouped symbol/string tables without running external tools.

`DecodeARM64` reads bounded ARM64/macOS relocatable objects into the same
section, symbol and relocation model. Symbol indices refer to the decoded
symbol order; section symbols use section-relative values. The reader copies
file-backed data and retains zero-fill extents, flags, bindings and descriptors.
`DecodeARM64WithAddresses` also returns original section bases for local
section-relative pointer relocations.
It rejects unsupported load commands, ARM64e, debug symbol records, scattered
relocations and metadata that the model cannot preserve. It validates paired
relocations and bounds aggregate retained section bytes to 256 MiB. Linked
images, archive extraction and symbol resolution belong to other consumers.

Create an `Object`, append `Section(segment, name)` and `Symbol` records, then
call `EncodeARM64`. `EncodeARM64Limit` additionally bounds output bytes before
allocation. The default limit is 256 MiB. Inputs remain unchanged.

`EncodeAMD64`, `EncodeAMD64Limit`, `DecodeAMD64`, `DecodeAMD64WithAddresses`
and `SectionAddressesAMD64` are explicit x86_64 entry points using the same
section/symbol model. They emit generic x86_64 CPU type/subtype and validate
`AMD64Reloc*` records. The ARM64 entry points and `SectionAddresses` retain their
existing architecture and validation. CPU subtype specialisations are rejected
by the amd64 reader; the model does not retain them. Both writers currently
require a deployment version of at least macOS 11.0.

Sections retain their native flags, byte data and power-of-two alignment
exponents. Zero-fill sections use `size` and consume no file bytes, including
large virtual extents. Section ordinals stay in input order; virtual zero-fill
follows file-backed regions. Names are 1–16 bytes without embedded zero bytes.
`SectionAddresses` returns the validated virtual section bases without encoding
file bytes, allowing consumers to construct local data relocation addends.

Section symbols use a one-based ordinal and section-relative `value`. Other
supported kinds are undefined/common, absolute and indirect aliases. Absolute
and common values retain all 64 bits; aliases use `target`. External/private
binding and native 16-bit descriptors preserve weak and dead-strip policies.
Symbols are stably grouped into local, externally defined and undefined/common
records for `LC_DYSYMTAB`; duplicate names remain separate entries.

The default deployment version is macOS 11.0, SDK zero (unspecified), with
`SubsectionsViaSymbols`. Set packed `minOS`, `sdk` and native `flags` explicitly
when needed. ARM64E and linked images are outside this writer's interface.
Symbol references are represented by native relocation records as described
below.

Append `Relocation` records to `Section.relocations`. `offset` is relative to
the section's bytes; `length` is log2(bytes). An `external` target indexes the
original `Object.symbols` list from zero; the writer remaps it after symbol
grouping. A local unsigned target is a one-based section ordinal, or zero for
absolute. Data bytes contain their in-place addends, including object-relative
addresses for local references. Symbol lookup and instruction layout remain
with the consumer.

Supported native forms are 32/64-bit UNSIGNED and SUBTRACTOR, BRANCH26,
PAGE21/PAGEOFF12, GOT and TLVP page/load pairs, four-byte PC-relative
POINTER_TO_GOT and signed 24-bit ADDEND. ADDEND stores its signed byte value in
`target` and must immediately precede a matching BRANCH26/PAGE21/PAGEOFF12.
SUBTRACTOR must immediately precede a matching UNSIGNED. Pairs share offset and
width. Whole groups are sorted by descending address; overlapping fields,
invalid targets, zero-fill relocations and incompatible instruction/flag/width
combinations are rejected. Instruction checks use the shared ARM64 descriptors.
Relocated instruction immediate fields must be zero; use an ADDEND record for
non-zero branch/page constants. This avoids stale bits when linkers fill fields.
Absolute eight-byte POINTER_TO_GOT is rejected because the current native
Apple linker and Mach-O LLD do not implement it.

The amd64 relocation constants cover UNSIGNED, SIGNED, BRANCH, GOT_LOAD, GOT,
SUBTRACTOR, SIGNED_1/2/4 and TLV. PC-relative fields are four bytes and may be
unaligned; unsigned pointers and subtractor pairs support four/eight bytes.
SUBTRACTOR is external and immediately precedes a matching UNSIGNED record.
GOT and TLV references require external symbols. Local signed/branch references
name sections; local unsigned references may also be absolute. Signed addends
remain in the original section bytes, including the adjustment for trailing
instruction bytes in SIGNED_1/2/4. No ARM64 ADDEND records apply to amd64.

Run the independent amd64 container controls on macOS with Rosetta:

```sh
AMD64_TEST_LLVM_MC=/path/to/llvm-mc \
AMD64_TEST_READOBJ=/path/to/llvm-readobj \
AMD64_TEST_LLD=/path/to/ld64.lld \
  sh tests/object/amd64_macho_test.sh /path/to/mehc
```

These compare native bytes, symbols and all ten relocation kinds with both
assemblers, independently inspect records, and link/execute fixtures with Apple
ld and LLD, archives, dylibs, dead stripping and TLS. Round trips retain a local
relocation control and C-produced debug/unwind/TLS sections. Malformed objects,
truncations, architecture/subtype mismatches and limits are rejected. This
container acceptance does not establish a Meh amd64 lowering backend or physical
Intel runtime acceptance.

Run `sh tests/object/macho_writer_test.sh /path/to/mehc` on native macOS ARM64.
The test requires Apple tools and LLVM's independent inspector/Mach-O linker.
It checks both Meh backends, malformed inputs and limits, independent metadata
inspection, Apple-assembled controls, Apple ld/LLD execution, archives, dylibs,
and dead stripping with explicit retention. Native reading also covers weak,
private and indirect symbols and large zero-fill sections.

`sh tests/object/macho_archive_reader_test.sh /path/to/mehc` builds a fresh
static runtime and reads each native and assembler-produced archive member.

`sh tests/object/macho_relocations_test.sh /path/to/mehc` checks meaningful
section bytes and relocation fields against both assemblers, then executes
Apple ld/LLD controls, archives and dylibs, including GOT, TLS, page crossings,
branch addends and 32/64-bit symbol differences. Signed addend boundaries retain
their type/flags. Reading and re-encoding both assembler controls preserves
meaningful bytes and relocation semantics; malformed input is rejected. Apple Clang 21 and LLVM MC 23 corrupt negative ADDEND flags;
the negative-addend function therefore has an equivalent subtraction control,
explicit record-word checks and execution through both linkers. Ignored
POINTER_TO_GOT payload bytes are normalised because the assemblers leave
different values there; its actual relocation fields and result are checked.
