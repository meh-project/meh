# mob

Installed as `bin/mob` by the repository's `mehc install` and included in
compiler distribution archives and installers.

Inspect POOKA objects, ENCL executables, ELF files and thin ARM64 Mach-O
executable/dylib and dSYM containers without compiler dependencies. Mach-O inspection includes headers,
load commands, segment/section extents, native symbol records (including STABS
and indirect names), runtime paths, dependency versions, UUIDs and checked
link-edit stream locations. Dyld exports retain names, flags, 64-bit values,
resolver fields and re-export metadata, including after symbol stripping.
Classic dyld rebases and ordinary/weak/lazy bindings show virtual sites,
dependency identities, symbol flags and signed addends. Strong overrides are
reported separately. Compact-unwind inspection covers regular/compressed pages,
coverage ranges, personality indexes, LSDA offsets and DWARF FDE hints.
DWARF frame inspection reuses the linker's CIE/FDE decoder, resolves function
addresses, checks compact-unwind hints and shows the original CFI bytes.
CFI bytecode is not executed. Unknown commands retain their encoded payload.
dSYM sections explicitly report whether they have file bytes; address-only
runtime sections are not decoded as unwind contents.
Signature inspection shows nested blob slots, versioned CodeDirectory fields,
identifiers, team names and code/special-slot hashes. Other signature payloads
retain their original bytes. Signatures are inspected without authentication.
Object-backed STABS debug maps show object paths/timestamps, source spellings,
joined function ranges and data addresses. Global addresses are resolved from
native definitions where available; missing definitions remain explicit.
Inspection does not open referenced objects or link their DWARF.
Stored DWARF 2–5 information units show headers, DIE hierarchies, numeric
tags, typed attributes, readable strings and exact string/block bytes.
Indexed strings/addresses and DIE references are checked and resolved.
Line tables show formats, file/directory entries, MD5 values, address/source
rows, operation indices, flags, discriminators and sequence ends. Declaration
and call-file attributes resolve to source paths without opening files.
Unknown line opcodes retain their original bytes. Legacy and version 5
range/location lists show contribution headers, offset arrays, encoded
operands and exact expression bytes. Referenced views resolve unit bases,
indexed addresses and list indexes while retaining base/default/end records.
Supplementary references remain explicit. Expression bytecode is not executed;
address-range tables show headers, unit references, padding and address/length
descriptors. Apple name/type/namespace/ObjC accelerator indexes show headers,
atom descriptions, bucket/hash arrays, name chains and typed entries, including
resolved DIE/unit references. Hashes and reference bounds are checked.
DWARF 5 name indexes show unit/signature lists, optional hashes, abbreviations,
typed pool records, shared name lists and resolved DIE/parent references.
ASCII hashes are verified; Unicode hashes retain their recorded values.
Chained/threaded fixups and debug tables not listed above are not decoded.
Current `mld` images use classic dyld streams and object-backed debug maps;
run `dsymutil` while the input objects are available to create a companion
for source/type DWARF inspection.
ENCL inspection supports legacy revisions 1/2 and chunked
revision 3, including code/data extents, ABI requirements, entry offsets,
opaque build identities, nested metadata and loader pointer fixups.

ELF inspection supports ELF32/ELF64 in both byte orders: headers, program and
section tables, interpreter paths, native symbols, extended indexes, REL/RELA
records, packed RELR words/sites and dynamic tags/library strings. It preserves encoded widths, flags,
unknown values and explicit/implicit addend distinctions. Dynamic strings can
be read through LOAD segments without section headers. Dynamic symbols are
recovered from SysV/GNU hashes or MIPS counts when their section view is absent.
Dynamic REL/RELA/RELR and PLT ranges are recovered too; explicit views show
their roles and shared record spans. Symbol-free relative relocations are
supported without fabricating a symbol table.

Add `--dwarf` to decode supported ELF DWARF 2–5 information and tables.
ELF32/ELF64, both byte orders, zlib/GNU compression and common absolute debug
relocations are supported. Relocatable objects retain their section-relative
or absolute symbol values. Unsupported compression or relocation operations
produce a diagnostic when DWARF decoding is requested; ordinary ELF inspection
continues to show the native container records independently. See the
[object reader limits](../../stdlib/object/README.md).

```sh
mehc build tools/mob/main.meh -o /tmp/mob
/tmp/mob object.pook
/tmp/mob program.encl
/tmp/mob program.dylib
/tmp/mob program.dSYM/Contents/Resources/DWARF/program
/tmp/mob program.elf
/tmp/mob --dwarf program.elf
/tmp/mob roundtrip object.pook rewritten.pook
```

Round trips apply to POOKA objects, preserve the object model and choose its smallest binary layout.
An existing output is rejected. The format is defined in
[the POOKA specification](../../../meh-docs/formats/pooka.md).

Run `sh tests/pooka/encl_decode_test.sh /path/to/mehc` for independent wire
fixtures, malformed boundaries and both compiler backends. Set `ENNUI_ROOT`
to compare acceptance with Ennui's actual loader.

`sh tests/object/macho_image_reader_test.sh /path/to/mehc` compares native and
Apple-linked images with the platform's C structures, on both compiler
backends, including malformed extents, symbol records and frame references.
Linked DWARF records and function ranges are compared with LLVM's decoder;
CFI bytes are checked against the original image.
Signature metadata is compared with `codesign`; page, special-slot and
CodeDirectory hashes are recomputed independently before and after stripping.

`sh tests/object/elf_image_reader_test.sh /path/to/mehc` checks API and CLI
fields against LLVM across seven ELF targets, both compiler backends and
independent malformed/width/byte-order fixtures. Malformed files produce no
partial inspection output.

`sh tests/object/elf_dwarf_test.sh /path/to/mehc` compares ELF debug DIEs,
attributes and source rows with Go and LLVM across seven targets, both
backends, relocatable objects, executables and shared libraries. Independent
wire fixtures cover widths, byte orders, compression and relocation bounds;
an Apple dSYM control also checks the shared table adapter.

`sh tests/object/macho_debug_maps_test.sh /path/to/mehc` compares API/CLI debug
maps with `dsymutil` for Apple/mld executables and dylibs, including dead
stripping, local names, archives and paths containing spaces. Wire controls
cover unsigned values, missing definitions, record budgets and malformed pairs
and ranges. Invalid maps produce no partial inspection output.
