# DWARF information units

`@inc object/dwarf` decodes uncompressed `.debug_info` payloads and their
abbreviations for DWARF versions 2–5, DWARF32/DWARF64 and both byte orders.
Pass a `Sections` instance to `Decode` for information units and their tables,
or `DecodeInfo` for information units alone. Their `Limit` variants set
the combined record budget. Empty input returns an empty `Info`; invalid
input returns an error and no partial model.

`Info.units` retains unit headers and DIE order. Each `Entry` has its
section-relative offset, numeric tag, abbreviation code, children flag and
unit-local parent index. `Attribute` preserves the declared and effective
forms, decoded kind, unsigned or signed value, string or raw block. Unknown
tags and attribute names remain numeric. Unknown forms produce an error
because their extent cannot safely be inferred.

Unit-relative references become section-relative DIE offsets. References
must identify an actual DIE boundary. String and address indexes resolve
through checked version 5 contributions, including bases declared after
their uses; the original indexes remain available. Supplementary-file
references, type signatures, section offsets and location/range-list indexes
remain explicit references in information-only mode. The full decoder resolves
range/location list references while retaining their encoded value. It does
not open files or execute expressions.

`Info.lineTables` preserves line headers, directory/file formats and entries,
MD5 values, complete address/source rows, unknown opcode encodings and header
padding. Operation indices, transient flags, discriminators and sequence
resets follow the line machine. Address, line-number and operand bounds are
checked. Versions 2–4 use the owning unit's address size, or
`Sections.addressSize` for unreferenced tables; version 5 carries its own size.
Segmented addresses and indexed line-header strings are explicitly unsupported.

Each unit identifies its line table by index. Declaration/call-file attributes
retain their encoded number and expose `fileKnown`/`filePath` after `Decode`.
`SourceFile(table, index, compilationDirectory)` resolves a file without
accessing the filesystem; joined path spellings retain dot components.
Legacy file index zero denotes no source; version 5 permits file entry zero.

`Info.listTables` indexes legacy `.debug_ranges`/`.debug_loc` sections and
version 5 `.debug_rnglists`/`.debug_loclists` contributions. It preserves
offset arrays, entry boundaries, encoded operands and expression bytes,
including unreferenced entries. Legacy sections use a compatible referencing
unit's address size, falling back to `Sections.addressSize` or an unambiguous
unit width. Version 5 headers carry their own widths; segmented addresses
are explicitly unsupported.

Referenced attributes identify `Info.lists` by their `list` index (`-1` when
absent). Each view applies its own unit's base and address-table context,
preserving base selections, bounded ranges, default locations and terminators.
Aliases reuse a view within a unit; separate units retain separate contexts.
Relative entries require a defined unit or selected base. Indexed references
must identify an entry boundary in the correct contribution. Address arithmetic,
reversed intervals, missing terminators and duplicate defaults are checked.
Expression bytecode is retained without interpretation.

`Info.addressRanges` decodes `.debug_aranges` sets, preserving contribution
headers, unit-header references, unsigned addresses/lengths, tuple offsets,
terminator locations and original alignment padding. Alignment is relative
to each contribution. Unit references must identify an existing header with
the same address size; version 2 tables support DWARF32/DWARF64 and address
widths of 1, 2, 4 or 8 bytes. Segmented addresses are explicitly unsupported.
Missing terminators, trailing tuples, zero-length descriptors and overflowing
ranges return no partial model.

`Info.appleTables` decodes version 1 Apple name, type, namespace and Objective-C
accelerator tables. Headers, atom descriptions, buckets, hashes, name chains,
multiple entries per name, fixed-width atom values and padding are preserved.
DIE/unit references resolve against information-unit boundaries; recorded tags
are checked against their DIEs. Unknown fixed-width atom columns retain typed
values, strings or bytes. Relative reference forms apply the table's DIE base.
The reader checks DJB name hashes, contiguous bucket groups, bucket starts,
chain extents, terminators and reference bounds. It does not load named files.
Unsupported versions, hash functions and variable-width atom forms return an
error. Header, bucket, hash, name, entry and atom records share the same budget.

`Info.nameIndexes` decodes DWARF 5 `.debug_names` contributions in both formats
and byte orders. Unit lists, foreign type signatures, optional bucket/hash
arrays, abbreviations, typed values, pool records and terminators are retained.
Names refer to pool indexes, preserving shared lists and suffixes; parents use
indexes too. Local DIE references resolve against checked compilation/type-unit
headers and DIE boundaries, including recorded tags. Foreign references remain
explicit without opening files. Invalid selectors, list boundaries, missing
terminators and parent cycles return no partial model. Unknown index columns
retain supported typed forms; address and indexed forms requiring an unavailable
unit context are rejected. Augmentation bytes and padding remain opaque.
ASCII name hashes are checked using case-folded DJB hashing. Unicode names
retain their recorded hashes with `hashVerified=false`, since the reader does
not implement DWARF's Unicode folding rules. All records and name-to-pool
references share the combined budget.

The default combined budget is `MaxRecords` (one million), covering units,
shared abbreviation declarations/specifications, DIEs, attributes and indexed
contributions. `Decode` also counts line tables, formats, entries, instructions
and emitted rows, plus list contributions, offsets, raw entries and resolved
views/entries and address-range contributions/tuples. Shared address tables
consume budget once. Input and
decoded/resolved string bytes are bounded by `MaxBytes`
(256 MiB); DIE depth is bounded at 1,024 and indirect-form depth at 16.
Abbreviation sets shared across units consume budget once.

`tests/object/dwarf_info.meh` covers byte order, DWARF64 headers, immediate
and reference limits, indirect/implicit forms, indexed contributions and
malformed inputs. `tests/object/macho_dsym_reader_test.sh COMPILER` also
compares every DIE, parent and attribute in real DWARF 2–5 executable/dylib
companions with Go's independent reader, using Apple ld and `mld` producers
and both compiler backends. It verifies API errors and CLI rejection without
partial output, line rows, source-file references and paths containing spaces.
It also checks a native Meh debug build with imported source files, ordered
rows, retained frame bytes and cleanup of valid and malformed models.
Address-range headers and descriptors are compared with LLVM, including
multi-unit output and malformed address-range contributions.
Optimised fixtures cover legacy and version 5 range/location lists. Go provides
independent resolved ranges; LLVM provides resolved locations and expression
operations, checked against exact expression bytes in the API and CLI.
Apple indexes are compared with LLVM's dumps and Go's DIE locations. C/C++
fixtures cover hash collisions, overloaded names, namespaces, template types
and inheritance; synthetic fixtures also cover byte order, padding, relative
references and unknown columns. Apple's dumper uses the `type_flags` label for
dsymutil's numeric type-flags extension; the reference normalises that spelling.
Name-index controls also compare LLVM's buckets, abbreviations, names, values
and parent references with API/CLI output and Go's DIE locations. Focused DWARF
4/5 controls cover sixteen Apple/mld executable and dylib companions, including
optimised C, C++/Unicode and multi-unit C, on both reader backends. The complete
DWARF 2–5 optimisation matrix remains available for final acceptance.
LLVM's independently decoded directory/file tables and Go's compilation
directories reconstruct reference paths where Go's version 5 reader mishandles
absolute filenames or relative filenames in directory zero. Comparison alone
normalises dot components; the public decoder retains their encoded spelling.

Format references: [DWARF 4](https://dwarfstd.org/doc/DWARF4.pdf) and
[DWARF 5](https://dwarfstd.org/doc/DWARF5.pdf), particularly information-unit
headers, abbreviations and attribute encodings in chapter 7.
