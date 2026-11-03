# Object and image readers

`@inc object` provides bounded object/image symbol inspection for ELF, Mach-O,
COFF and PE. `Parse` uses `MaxObjectBytes`; `ParseLimit` and `ParseReaderLimit`
accept explicit input limits. `Object` contains normalised sections and symbols;
fat Mach-O inputs retain separate slices. Format-specific fields are not all
represented in that normalised model.

`Parse` accepts little-endian ELF32/ELF64. The detailed ELF API below supports
both byte orders.

`ParseELFImage` provides a detailed ELF32/ELF64 container index in either byte
order. It retains identification bytes, ABI/machine flags, entry addresses,
program headers, section headers and names, including null and NOBITS records.
Virtual/physical addresses and unused file offsets retain their unsigned
widths. Encoded counts/indexes remain available alongside resolved arrays,
including section-zero extensions. `ParseELFImageLimit(bytes, byteLimit,
recordLimit)` bounds input and decoded records independently. File extents,
section overlap, alignment, load ranges, interpreter strings and name tables
are checked; errors return no partial image. `symbolTables` retains native
symbols (including the null entry), linked string tables, local/global
boundaries, encoded/resolved section indexes and auxiliary extended-index
records. Values, sizes and every binding/visibility bit are preserved.
`relocationTables` retains REL/RELA records, linked symbol/target indexes,
full-width sites and raw info words. Explicit signed addends are distinguished
from implicit addends in target bytes. MIPS64EL's mixed-endian info words keep
their original bits while exposing the correct symbol and compound type.
Container relocation records are inspected without applying operations.
RELR tables preserve packed words and their expanded record spans. Relative
sites have `relative=true`, no symbol/type index (`-1`), and no explicit
addend. Every bitmap address and the expansion budget are checked before
allocating expanded sites, including 32-bit and terminal-address boundaries.
`dynamicTables` joins matching section/program views, preserves signed tags
and unsigned operands, and resolves dependency, soname, path and audit strings.
Program views work without section headers through checked file-backed LOAD
mappings, including high virtual addresses. DT_NULL ends interpreted records;
the remaining padding retains its file extent. Conflicting views, metadata
and invalid strings fail explicitly. Missing dynamic symbol views are recovered
through SysV/GNU hash metadata or MIPS symbol counts, with checked file mappings,
symbol/null/string validation and inferred local boundaries. Symbol tables
retain their file extents and dynamic-table provenance; encoded section indexes
remain available even when the section headers are absent.

Dynamic REL, RELA, RELR and PLT ranges are also recovered without section
headers. `relocationViews` maps each dynamic role to its decoded table span,
sharing records for exact aliases and contained ranges. Table extents and
resolved symbol-table indexes remain available alongside native section links.
Relocations using symbol index zero can be inspected without inventing a
symbol table. Empty dynamic ranges retain their raw tags without reading data.
Incomplete ranges, incompatible overlaps, invalid entry sizes and missing
required symbols fail explicitly. View records share the decoded-record bound.

`DecodeELFDWARF(data, image)` decodes the supported tables described in
[`object/dwarf`](dwarf/README.md). It loads ELF32/ELF64 debug sections in either
byte order, including MIPS debug section types, standard zlib compression and
GNU `.zdebug_*` compression. Recognised sections share a 256 MiB decompressed
byte bound. `DecodeELFDWARFLimit` shares its record budget between debug
relocations and DWARF records; errors return no partial model.

For relocatable objects, common absolute REL/RELA data relocations on x86,
ARM, PowerPC and MIPS are applied to private copies, preserving the input
bytes. Symbol values remain section-relative or absolute as encoded; no
linked layout is invented. Linked executable/shared-library debug contents
are already relocated. Unsupported compression, unresolved symbols,
unsupported relocation operations, overlapping writes and field overflow
are diagnosed. Zstd compression, TLS and PC-relative debug relocations are
not decoded. Container inspection remains available independently.
The layouts follow the [System V ABI](https://gabi.xinuos.com/elf/02-eheader.html).

`sh tests/object/elf_image_reader_test.sh /path/to/mehc` compares every retained
container field with LLVM's independent JSON reader for objects, static and
dynamic executables and shared libraries across seven target architectures.
Wire fixtures cover both widths and byte orders, extended counts, unsigned
boundaries and malformed tables. Both compiler backends receive exact-limit
and zero-leak checks. Symbol fields are compared with LLVM, including weak,
absolute, section and extended-index records; malformed table links, null
entries, local boundaries, strings and auxiliary indexes are rejected.
Relocation controls compare native records with LLVM, including signed addend
boundaries, implicit addends, unknown types, MIPS64 compound fields and invalid
entry sizes, links and symbol indexes.
Packed relative sites are compared with LLVM for wire fixtures and actual
linker output; empty bitmaps, high values, address overflow and expansion
limits have native/LLVM zero-leak and CLI rejection controls.
Dynamic metadata is compared with LLVM, including section/program-only views,
unknown tags, high addresses, terminators and malformed string mappings. GNU
audit names absent from LLVM's printer use the independent wire fixture's
declared string value.
Stripped and sectionless fixtures cover SysV/GNU/both hash styles, empty GNU
buckets, unhashed imports, MIPS counts and malformed hash/symbol data. Where
LLVM's sectionless printer omits GNU-only/MIPS-count symbols, the unchanged
symbol records from its original section-backed output provide the reference.
Sectionless relocation fixtures reuse LLVM's original section-backed records
as an independent oracle because its dynamic-relocation JSON is malformed.
Controls cover REL/RELA/RELR, PLT-only images, aliases, contained ranges,
symbol-free relative records, empty ranges and malformed metadata on both
backends. API errors return no partial model; CLI errors print no partial dump.

For Mach-O images without native symbols, name inspection shares the checked
dyld integer-operand readers, including Apple's negative addends and wrapped
address advances, without expanding pointer fixups.

`ParseMachODylib` reads the install name, ordered dependencies and export trie
of thin little-endian 64-bit ARM64 (base subtype 0) and x86_64 (base subtypes
3 or 8) dylibs. Export metadata retains names, kinds, resolver values and
per-symbol re-export targets. This metadata reader does not link or load code.

`ParseMachOImage` provides a detailed container index for thin little-endian
ARM64 executables, dylibs and dSYM companion files. Its `MachOImage` retains load-command order,
64-bit virtual extents, file extents, zero-fill sections, protection/section
flags, native nlist records, STABS and indirect target names. Known commands
expose named numeric fields and strings. Unknown commands retain their kind
and checked input offset/size. No code or section contents are copied.
`MachOImageSection.fileBacked` distinguishes stored contents from zero-fill
and address-only dSYM sections. Companion runtime sections retain their
virtual extents without being interpreted as file bytes or unwind records.
`DecodeMachODWARF(data, image)` extracts stored information-unit payloads
and uses [`object/dwarf`](dwarf/README.md) to decode source/type DIEs and
attributes. It does not open referenced object paths. The `Limit` variant
accepts a combined record bound; malformed payloads return no partial model.
Line programs decode into directory/file tables and address/source rows;
declaration and call-file references resolve without opening source files.
Legacy and version 5 location/range lists retain encoded entries and expose
unit-specific resolved views, including indexed addresses and default locations.
Expression bytecode is shown without execution.
Address-range tables preserve headers, padding and unsigned range descriptors,
and resolve compilation-unit header references.
Apple accelerator tables expose bucket/hash/name chains and typed atom values,
including collisions, overloaded names and resolved DIE/unit references.

`tests/object/macho_dsym_reader_test.sh COMPILER` compares executable/dylib
companions from Apple ld and `mld` with Go's independent Mach-O reader. It
checks API and `mob` output, address-only runtime sections, stored debug
sections, DWARF 2–5 DIEs/attributes, line rows/source references, input bounds and malformed containers
and payloads with both backends.

`DecodeMachODebugMap(image)` groups object-backed Darwin STABS maps, preserving
object paths, timestamps, optional source spellings and raw record indices.
It joins `N_FUN` starts/ends into checked function ranges and reads `N_STSYM`
data sites. `N_GSYM` addresses resolve through native definitions; absent
definitions remain explicitly unresolved. It neither opens objects nor links
DWARF. Legacy records outside object groups remain available in the raw symbol
table. `DecodeMachODebugMapLimit` bounds the combined object/symbol count;
the default is `MaxMachODebugMapRecords` (one million). Invalid pairs, section
ranges or ambiguous global definitions return no partial map.

`MachOImage.exports` decodes the dyld export trie independently of symbol-table
presence. Regular, weak, thread-local, absolute, resolver and re-export records
retain their encoded fields, including all 64 value/resolver bits. The bounded
`DecodeMachOExports(bytes, offset, size, dylibCount)` interface is also available
separately. It checks names, flags, trie structure and re-export ordinals;
provider lookup remains with the linker or loader.

`DecodeMachORebases` and `DecodeMachOBindings` read classic ARM64 dyld opcode
streams from checked input ranges. Segment sizes follow load-command order.
Bindings retain stream kind, symbol flags, ordinal and signed addend; weak
streams also expose strong-definition markers without sites. Lazy records
preserve state across DONE markers. The `Limit` variants bound expansion before
allocating repeated records; defaults allow at most `MaxObjectBytes / 8`
records. Threaded binding and chained-fixup decoding remain separate work.
Address advances follow dyld's unsigned wrapping semantics, with every emitted
site checked against its segment. Apple's ten-byte negative addend encoding
is accepted alongside canonical SLEB64; wider payloads are rejected.
State rules follow Apple's [dyld implementation](https://github.com/apple-oss-distributions/dyld/blob/main/common/MachOAnalyzer.cpp).

`DecodeMachOUnwindInfo(bytes, offset, size)` reads version-one compact-unwind
metadata, including regular and compressed pages, common/local encodings,
personality indexes, LSDA mappings and zero-encoding gaps. Ranges retain their
image-relative boundaries and raw encodings, including DWARF FDE hints.
An empty section returns an empty model. The `Limit` variant bounds expanded
ranges. Page/table extents are checked for overlap before ranges are decoded;
the reader does not execute unwind operations or interpret CFI bytecode.
`MachOImage.unwind` decodes a present `__TEXT,__unwind_info` section automatically
and remains nil when that section is absent.

`DecodeMachOCodeSignature(bytes, offset, size)` indexes big-endian embedded
signature blobs and versioned CodeDirectories using Apple's SDK
`kern/cs_blobs.h` layout. Records retain slot/parent relationships, file extents,
identifiers, team names, hash-table locations and unsigned numeric fields.
Scatter vectors, execution ranges, runtime and linkage fields are decoded when
their directory version includes them. Unknown blob payloads remain encoded.
The `Limit` variant bounds total blob/scatter records; the default is
`MaxMachOSignatureRecords`. Nested indexes, strings, hash tables and optional
data must fit their containing blobs. Reserved trailing signature storage is
retained separately from the used SuperBlob length. This API does not verify
hashes, requirement expressions or CMS authenticity.

`ParseMachOImageLimit` accepts a caller-selected input bound, including signed
images larger than an unsigned writer's limit. Errors return no partial image.
`MachOImage.rebases`, `bindings` and `strongDefinitions` decode the classic
opcode streams automatically. Bindings identify their stream and library
ordinal; `dependencies` preserves the corresponding load-command order.
Other stream payloads remain encoded. Container, string, symbol-group and
stream extents are checked. This API does not assert that dyld can load an image or verify
its code signature.

`sh tests/object/macho_image_reader_test.sh /path/to/mehc` compares the detailed
model with an independent C reader using platform Mach-O structures. Both
compiler backends cover Apple/native signed images, zero-fill storage, STABS,
full-width values, aliases, unknown commands and malformed extents, with
zero-leak checks on success and failure paths.
Export output is compared with `dyld_info` before and after symbol stripping.
Classic fixup sites, addends, ordinals and strong overrides are compared with
LLVM's independent tables. Current Apple ld encodings rejected by LLVM's
ordinary-bind reader have separate bit-pattern/address controls; its remaining
tables still provide independent comparisons.
`macho_dylib_test.sh` additionally checks independent wire fixtures, unsigned
value boundaries, resolver and re-export forms, invalid flags and trie cycles.
`macho_dyld_opcodes_test.sh` checks independently encoded opcode families,
state transitions, signed/unsigned 64-bit boundaries, bounded expansion and
invalid streams with both compiler backends and zero-leak checks.
`macho_unwind_info_test.sh` compares the compact-unwind reader with a platform
C decoder for native/Apple pages, page boundaries, personalities, LSDA, gaps
and independent compressed-page fixtures. Invalid tables, overlapping/reused
pages, inconsistent LSDA records and record limits also receive zero-leak
checks on both backends.
`macho_signature_reader_test.sh` checks independent wire fixtures for every
supported CodeDirectory layout, full-width values, nested/unknown blobs,
record limits and malformed extents on both backends with zero-leak checks.
The image-reader tests compare `mob` signature metadata with `codesign` and
independently recompute code-page, special-slot and CodeDirectory hashes.

The separate [`object/encl`](encl/README.md) module reads ENCL executables;
`object/pooka` reads and writes POOKA relocatable objects.
