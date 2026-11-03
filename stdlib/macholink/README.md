# Mach-O linker components

`@inc macholink` contains reusable components for native Darwin ARM64 linking.
`DecodeEHFrame` indexes bounded Darwin CIE/FDE records without changing their
bytes or interpreting CFI. It validates backward CIE references, record and
integer boundaries, supported augmentation and fixed-width address forms.
Addresses remain encoded until relocation/layout.

`EncodeUnwindInfo` writes ARM64 version-one unwind tables from final instruction
ranges, with regular second-level pages, explicit gaps, personality GOT offsets
and LSDA indexes. DWARF fallback encodings retain the caller's FDE offsets.
It validates ranges and encoding limits without changing the input records.
`LinkImage` converts ordinary ARM64 compact unwind input records into these
tables, following retained code through full links, weak coalescing and dead
stripping. PC-relative DWARF frames are matched to their functions, retained
with their CIEs and repacked with corrected CIE references and function
displacements. Relocation-free frames and FDE-only input are supported.
Local and external function relocations retain their original body when a weak
definition loses selection. Unsupported CIE augmentation, personalities, LSDA
and ranges crossing atom boundaries fail explicitly.

`ResolveSymbols` takes named, decoded `macho.Object` units and a list of
required external names. It returns selected definitions, sorted unresolved
references and their weak-only subset without assigning addresses or loading
archives.

Strong definitions override coalescible weak definitions, which override common
symbols. A weak definition is coalescible under Apple ld semantics only when
its object has `MH_SUBSECTIONS_VIA_SYMBOLS`; otherwise it behaves as strong
for duplicate detection and selection. The first coalescible weak definition
wins. Absolute definitions remain strong even with an input `N_WEAK_DEF` bit;
they do not coalesce or become automatically hidden. Their final symbol and
export records omit weak flags. Common symbols merge their largest size and
alignment. Undefined weak
references are retained for archive and dynamic-provider lookup. Selected indirect aliases require their
targets; cycles and duplicate non-coalescible definitions are errors.

`SelectInputs` accepts ordered explicit objects and named `ar.Archive` inputs,
lazily decoding
needed Mach-O members and retaining their extraction order. Weak undefined
references participate in extraction, and archive definitions may replace
commons. Darwin indexes can omit common symbols, so those are inspected in
member order; an existing common does not extract another common. Explicit
force-load includes every member at its input position. `SelectArchives` is a
convenience form that places explicit objects before archives. Remaining unresolved symbols are returned
for subsequent provider lookup.

`object.ParseMachODylib` reads the identity, ordered load dependencies and
dyld export trie of a thin little-endian ARM64 or x86_64 dylib. It retains per-symbol re-export names
and ordinals; resolving those providers remains separate work.

`tapi.Parse` reads the structured TAPI v4 text-stub syntax used by Apple SDKs,
including inline documents, target-scoped groups and flow lists. It retains
fields and linker directives. `tapi.SelectMacOSARM64` selects compatible
target groups using Apple ld's ARM64, ARM64e and ARM64e.x1 precedence; it does
not apply deployment-version or linker-directive policy. `tapi.ParseDirective`
retains supported `$ld$` metadata, and `tapi.MatchesMacOS` compares its exact
version or previous-library range against a deployment target. Applying the
actions with `tapi.BuildProvider` produces exports, re-exported libraries and
previous-library redirects. `StubLibrary` and `BinaryLibrary` convert those
providers and Mach-O dylibs into a `DynamicIndex`. Its lookup follows ordered
re-exports, prefers strong definitions, honours previous-library redirects and
retains missing indirect-library diagnostics. `ResolveDynamic` applies lookup
to the unresolved object/archive symbols. Weak matches retain their weak flag
for the output writer's coalescing policy. Client policy and linked-image
generation remain separate work. Unsupported YAML constructs are rejected
rather than interpreted as linker metadata.

`ResolveInstructionRelocation` applies ARM64 branch, page and page-offset
relocations to final instruction and target addresses. GOT and TLVP targets
are supplied as allocated pointer-slot addresses; branch-island placement
remains with the layout consumer. `ResolveRelocation` also handles ADDEND and
SUBTRACTOR pairs, 64-bit pointers and PC-relative GOT pointers. The consumer
supplies resolved addresses; `ApplySectionRelocations` writes the resulting
fields into a checked copy of a section. Emitting runtime rebase or bind
information for pointers remains with the consumer.

`PlanSections` groups input sections by segment and section name, preserving
their contribution order, alignments, zero-fill extents and first-input flags.
It records conflicting section types and retains input attributes for later
dead stripping. `PartitionAtoms` identifies symbol-bounded regular and
zero-fill atoms, alternate entries, initializer tables and explicit retention;
objects without subsection splitting and other section kinds remain whole.
`TraceAtoms` follows live relocation references from selected
roots and retention marks, reporting live commons and unresolved names. It
conservatively keeps all atoms for uncertain addended references.
`CoalescedAtoms` identifies losing regular/zero-fill weak definitions after
symbol selection. Retaining the losing weak name cannot restore its body,
but independent aliases and local references can require its original bytes.
Absolute definitions have separate liveness records because they occupy no
atom. Dead stripping removes unused absolute exports and their override markers,
while live references, export roots and explicit retention preserve them.
Full links retain other atoms and preserve undefined declarations;
dead-stripped links resolve only references from retained atoms.
`ResolutionForLiveReferences` passes only live unresolved names to dynamic
lookup while retaining Apple ld's default weak-reference mismatch policy,
which also considers declarations from dead atoms in selected objects.
`PlanLiveAtoms`, `LiveAtomBytes` and `AddressLiveAtoms` place retained atoms,
preserve input alignment phases and map their bytes and addresses.
`ApplyLiveAtomRelocations` resolves and patches retained sites using those
addresses. `CollectLivePointerFixups` collects rebases, binds and weak-coalescing
records for retained pointer sites, including signed addends and the selected
weak-import policy;
linker-generated slots remain the caller's responsibility. `LinkImage` connects
these primitives when dead stripping is requested. `PlaceSegments` places
an explicitly ordered section plan using a caller-supplied header reservation,
image base and page size. It tracks virtual and file extents independently,
including zero-fill-only segments, and returns the next location for __LINKEDIT.
`DecodeUnit` and archive extraction retain original section addresses;
`AddressInputs` associates them with placed sections, and
`ObjectSymbolAddress` resolves local and selected object symbols using those
addresses and caller-supplied common allocations. `ResolveSectionTargets`
turns the decoded relocation records into targets for section patching,
using caller-supplied branch, GOT, TLVP and external allocations where needed.

`EncodeDyldInfo` encodes ordinary 64-bit pointer rebases and binds, retaining
library ordinals, weak-import flags and signed addends. `EncodeWeakBindings`
encodes alphabetically grouped coalescing sites and strong-definition markers;
assign its result to `DyldInfo.weak`. Weak sites may also appear in the
ordinary streams, but must not overlap within the weak stream. `EncodeImage`
places these streams in __LINKEDIT and writes their load-command fields and
image flags. Lazy binding remains the consumer's responsibility.

`EncodeExportTrie` writes a deterministic, path-compressed dyld export trie
for ordinary, weak, thread-local, absolute, re-export and stub/resolver
metadata. Static-resolver flags remain unsupported. The image writer supplies
final image-relative addresses and places the trie in __LINKEDIT.

`ImageHeaderSize` and `EncodeImage` write a bounded, unsigned ARM64 executable
or dylib from already placed sections, caller-supplied UUID, dependencies and
ordered runtime search paths, and encoded dyld streams. The caller reserves
space for signing and provides all relocated section bytes. A prepared
`ImageOptions.symbolTable` adds LC_SYMTAB/LC_DYSYMTAB and places native symbol
and string tables in __LINKEDIT. Dyld stream sizes include their alignment
padding so Apple stripping utilities can safely repack them. Atom selection
and debug-map generation remain with the consumer.

`EncodeImageSymbols` encodes native `nlist_64` records and shared strings with
LC_DYSYMTAB group counts and an input-index map. Section symbols use final
virtual addresses. Local/debug records retain input order; external definitions
and imports sort by name. Native descriptors, indirect aliases and STABS are
retained. Attach the result to `ImageOptions.symbolTable` after assigning final
addresses. `LinkImageOptions.symbolPolicy` selects `SymbolsNone` (the API
default), `SymbolsExternal` (public definitions and imports), or `SymbolsAll`
(also local and private definitions). Collection follows selected definitions,
aliases, common allocation and retained atoms, omitting temporary assembler
labels. Section ordinals follow output load-command order. Prepared tables
cannot be combined with collection. `DarwinCommand` retains symbols by default;
`-x` removes non-global names while preserving debug-map entries.

`DarwinCommand` returns unsigned bytes. `DarwinAdHocSigning(arguments)` selects
the Apple ARM64 default and ordered `-adhoc_codesign`/`-no_adhoc_codesign`
overrides, consuming option operands with the command parser's arity rules.
Consumers apply this policy after their final image changes.
`SignAdHocImage(bytes, identifier)` produces a SHA-256 linker ad-hoc signature
entirely in Meh, without modifying its input. It requires header padding and a
final `__LINKEDIT` segment, and can replace a terminal signature deterministically.
The bare CodeDirectory carries no entitlements, requirements or signing identity.
The standalone `mld` and compiler's in-process path use this API; it neither
launches a signing utility nor writes a file.

`LinkImageOptions.warnings` records recoverable missing indirect-library
diagnostics and is reset on each `LinkImage` call. A later provider can satisfy
the import; unresolved imports retain the missing-provider error context.
`DarwinCommandWithWarnings(arguments, warnings)` appends these warnings to the
supplied list; `DarwinCommand` retains its existing signature. The standalone
`mld` prints each warning once. Invalid selected providers remain errors.

`DarwinCommandWithInputs(arguments, warnings, files)` accepts a caller-owned
`DarwinInputFiles` acquisition. File bytes, canonical paths, modification times,
presence and directory observations are retained across lookup and linking. Consumers receive
independent byte copies. After `seal()`, unknown reads set `complete` false; `permitDerived(path)`
allows explicitly compiler-produced objects without changing provider identity.
Callers must check completeness before publishing a cache entry. The ordinary
command wrappers create one input acquisition per invocation.

`StripImageSymbols(bytes)` removes the terminal nlist/string tables from an
unsigned image produced by this linker, without modifying its input. It retains
dyld exports and bindings, section bytes, UUIDs and virtual reservations. It
rejects signatures, embedded debug sections, unknown commands and metadata
requiring symbol-index rewriting. Generate debug companions before stripping
and sign the result afterwards. The compiler uses this API for in-process
links; external linker selections keep their existing stripping tools.

`LinkImageOptions.debugMap` enables object-backed STABS maps when symbol
retention is enabled. Debug sections stay in the original objects and do not
retain otherwise dead code. Maps carry final function ranges and data
addresses; `dsymutil` reads source and type information from the named objects.
`Unit.name` must identify an accessible object or `archive(member)` while
generating a dSYM. `Unit.debugTimestamp` holds its modification time in seconds;
zero supports deterministic objects. The Darwin command path enables maps,
normalises object/archive paths and records filesystem/member timestamps.
Object timestamps come from the held input context; archive-member timestamps
come from the held archive bytes.
Function ranges must remain contiguous after layout. Runtime references into
debug sections fail. Generate the dSYM before removing the input objects.

`LinkImage` connects object and archive selection, common allocation, section
placement, relocation, rebases, exports and image writing. It supports ordinary
dynamic imports, including weak definitions exported by dylibs, weak references
to available symbols, GOT slots and non-lazy call stubs. Imported weak definitions
retain their ordinary bindings and gain coalescing records for pointer and GOT
sites. Its dead-strip path selects retained atoms before relocation and
image writing. Mixed weak and strong declarations use Apple ld's default
non-weak import policy across all binding sites. An explicit `dynamicLookup`
option allows unresolved imports to be looked up in the process at load time,
including weak imports. Public weak section definitions supplied by objects
retain their weak export and image flags. External calls, GOT loads and pointers
participate in coalescing; direct page-address references stay local, as under
Apple ld. Private weak section definitions bind locally and remain hidden,
including their call, GOT, pointer and subtraction references.
`weak_def_can_be_hidden` definitions also bind locally and can be dead-stripped
when unused. Coalescible duplicates prefer a strong replacement, then ordinary
public weak definitions, explicit private definitions and automatically hidden
public inputs, retaining input order within each weak category.
Losing bodies are discarded without discarding adjacent definitions.
Section and local aliases retain their original bytes; indirect
aliases follow the selected target. Calls and GOT loads stay local when a
strong alias or persistent local label shares the selected weak body, while
absolute weak-name pointers still coalesce. Weak-marked absolute definitions
follow the ordinary strong-absolute rules, including duplicate diagnostics,
visibility, dead stripping and override markers for weak dylib providers.
Public weak-symbol subtraction remains rejected. Retained strong definitions emit
dyld override markers for weak exports in explicit dylibs and indirect
providers searched during import resolution, including later explicit
providers hidden by an earlier strong provider. Unused re-exports stay lazy.
Private strong overrides retain their markers without setting the public weak-definition
header flag; dead-stripped definitions emit no marker. Strong thread-local
definitions support local descriptors, zero-filled and initialised templates,
TLVP slots, thread-local exports and imports from dylibs. Template sections stay
contiguous and preserve relative alignment; descriptor offsets receive no dyld
rebase. TLS sections remain whole during dead stripping. Weak TLS definitions
and imports, TLS pointer and initialiser sections and branch
islands remain unsupported. The dead-strip path also rejects legacy constructor,
live-support, interposing and init-offset input sections. The Darwin `mld`
command-line path and the compiler's exact bare `--linker=mld` selection use
this in-process linker on macOS ARM64. The supported subset includes simple
compiler-generated Meh dylibs; full weak-definition coalescing remains open.

This is not yet a complete linker. It accepts only a subset of Apple's linker
dialect; full client policy, relocation coverage, debug and unwind support,
and weak-definition coalescing remain outstanding. Apple ld remains the default
compiler linker.

`sh tests/object/macho_debug_maps_test.sh /path/to/mehc` compares debug maps
with Apple ld for executables and dylibs, object/archive inputs, paths with
spaces, local-symbol removal and dead stripping. Both compiler backends run
the reusable API controls and command path. Platform tools verify the dSYMs
and resolve source locations; linked executables and dylibs are exercised.

`sh tests/object/macho_thread_local_test.sh /path/to/mehc` checks both compiler
backends against Apple-linked executables and dylibs, including cross-linker
imports, template alignment, runtime-style local descriptors, malformed inputs
and eight-thread isolation, with and without dead stripping.

Run `sh tests/object/macho_symbols_test.sh /path/to/mehc` on macOS ARM64. It
checks both compiler backends and compares weak/common/strong behaviour with
Apple ld using independently assembled objects.

`sh tests/object/macho_archive_select_test.sh /path/to/mehc` checks archive
rescanning, weak imports, commons, member ordering, force-load and a generated
runtime archive against Apple ld controls on both compiler backends.

`sh tests/object/macho_dylib_test.sh /path/to/mehc` checks dylib exports and
re-exports, dynamic lookup and libSystem's inline providers against Apple-linked
images and a synthetic ordinal fixture.

`sh tests/object/macho_link_fixups_test.sh /path/to/mehc` compares branch and
page fixup bytes with Apple ld and checks invalid and boundary cases.

`sh tests/object/macho_link_data_test.sh /path/to/mehc` compares decoded data
relocation pairs and GOT-relative fields with Apple ld output.

`sh tests/object/macho_sections_test.sh /path/to/mehc` compares section sizes,
alignments and contribution order with Apple ld in both input orders.

`sh tests/object/macho_segments_test.sh /path/to/mehc` compares segment and
section placement, input bases and symbol addresses, including a large
zero-fill region, with Apple ld.

`sh tests/object/macho_dyld_info_test.sh /path/to/mehc` installs generated
opcode streams in an Apple-linked test image and compares dyld's decoded
fixups with the original image, then loads it and checks the patched pointers.

`sh tests/object/macho_weak_bindings_test.sh /path/to/mehc` compares generated
weak-binding tables with Apple ld and checks weak coalescing, signed pointer
addends and strong overrides under both load orders. It uses LLVM's object
inspection tool as an independent decoder.

`sh tests/object/macho_weak_imports_test.sh /path/to/mehc` compares imported weak
definitions with Apple ld, including direct calls, GOT loads, signed pointer
addends, dead stripping, weak coalescing and strong overrides.

`sh tests/object/macho_weak_definitions_test.sh /path/to/mehc` checks object
definitions in combined/separate inputs, executables/dylibs and full/dead-stripped
links. Both compiler backends and the Darwin command parser are compared with
Apple ld, including direct page addresses and weak/strong preload behaviour.

`sh tests/object/macho_weak_duplicates_test.sh /path/to/mehc` checks duplicate
selection, strong replacements, force-loaded archives, regular/zero-fill storage,
retention marks and losing-body undefined references against Apple ld. It also
checks that full links preserve unrelated private code and literal sections.

`sh tests/object/macho_weak_aliases_test.sh /path/to/mehc` compares section,
local, indirect and alternate-entry aliases with Apple ld under duplicate/strong
selection, dead stripping and preloaded definitions, including alias retention.

`sh tests/object/macho_weak_overrides_test.sh /path/to/mehc` checks strong
overrides of weak dylib exports, including private, indirect, common and
absolute definitions, unused definitions, provider order and re-exports. It
compares weak-binding markers, header flags and both runtime load orders with
Apple ld for full and dead-stripped images.

`sh tests/object/macho_weak_visibility_test.sh /path/to/mehc` compares public
and private weak selection, same-file references, strong replacements,
archive extraction, aliases, private subtraction and retention with Apple ld,
including export visibility, image flags and weak/strong preload behaviour.
It also checks `weak_def_can_be_hidden`, explicit-private combinations and
Clang C++ inline functions with and without an escaping function address.

`sh tests/object/macho_export_trie_test.sh /path/to/mehc` validates generated
export tries with dyld inspection and runtime lookup, including re-exports,
shared prefixes, non-ASCII names and a 3,000-symbol fixture.

`sh tests/object/macho_image_test.sh /path/to/mehc` emits, validates, signs and
runs a small executable and ordinary/weak dylibs on both compiler backends.
The fixtures use cross-object branches, rebased internal pointers, weak-binding
metadata and a libSystem binding.

`sh tests/object/macho_image_symbols_test.sh /path/to/mehc` checks symbol-table
encoding with the platform's C nlist/STABS definitions and both compiler
backends, including ordering, aliases, visibility, ordinals and invalid fields.
It also signs and runs symbol-bearing executables/dylibs before and after
Apple debug/full stripping, checking 20,000 rebased pointers and empty tables.

`sh tests/object/macho_strip_test.sh /path/to/mehc` checks internal stripping
with both compiler backends, executable/dylib loading, 20,000 rebased pointers,
export lookup, strict signature verification, input immutability, idempotence,
malformed inputs and zero-leak API checks.

`sh tests/object/macho_retained_symbols_test.sh /path/to/mehc` checks collected
symbols in full and dead-stripped executables/dylibs with both compiler backends.
A platform nlist decoder validates section ordinals, visibility, aliases,
commons, local absolute references and weak import descriptors. The signed
images also run or load through dyld.

`sh tests/object/macho_key_boundaries_test.sh /path/to/mehc` checks distinct
section pairs, re-export visits and linker argument lists whose text would
collide under a separator-only key, with both compiler backends.

`sh tests/object/macho_linker_test.sh /path/to/mehc` links object and archive
fixtures through `LinkImage`, then validates, signs and executes the images.
They exercise SDK imports, call stubs, GOT slots, pointer bind addends and an
`@rpath` dependency found through the output image's runtime search path. They
also compare dynamic-lookup bindings against Apple ld and exercise host symbols
and missing weak and strong imports at runtime.

`sh tests/object/mld_darwin_test.sh /path/to/mehc` exercises the initial Darwin
command-line path, including executable and dylib output, archive loading,
library and framework search, and dynamic imports from SDK stubs and binary
dylibs, including SDK re-export providers.

`sh tests/object/macho_atoms_test.sh /path/to/mehc` compares atom boundaries,
reachability and retained layout with Apple ld maps, including alternate
entries, cross-object references, zero-fill alignment, relocated bytes and
retained pointer fixups. It also signs and runs an image built from the
retained-atom primitives.

`sh tests/object/macho_unwind_info_test.sh /path/to/mehc` checks the independent
unwind table writer with both compiler backends. A C decoder using the platform
ABI structures checks address lookups, page boundaries, personality and LSDA
indexes, gaps, maximum offsets and malformed inputs. Apple-linked frame,
frameless and DWARF records provide decoder controls.

`sh tests/object/macho_eh_frame_test.sh /path/to/mehc` compares decoded
Apple-assembled and native Meh debug records with LLVM's DWARF decoder.
Both compiler backends exercise CIE versions, address widths, extended lengths,
64-bit integer limits, CIE groups, padding, truncation and malformed inputs.

`sh tests/object/macho_compact_unwind_test.sh /path/to/mehc` checks executable
and dylib unwind tables against Apple ld, including live stack walks through
framed functions, external function relocations with signed addends, weak
selection, strong replacements and discarded functions with undefined calls.
Both compiler backends cover full/dead-stripped links and malformed records,
including DWARF frame address checks after pruning earlier records, frames
without relocations and FDE-only inputs.

`sh tests/object/tapi_test.sh /path/to/mehc` checks text-stub parsing with both
compiler backends, Apple ld target-selection controls, and the installed SDK's
libSystem, libc++ and Foundation stubs. It also checks deployment-version
boundaries and previous-library identities against Apple ld.
