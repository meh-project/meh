# Binary inspection

Run `mob FILE` for a text listing or `mob --json FILE` for the versioned
`mob/v1` report. Both forms read the input in place. Use `--dwarf` with an
ELF or Mach-O image to include its stored debug information.

A report identifies its format and total file size. For a regular linker
archive, each member has a name and size. Recognised members contain a nested
image report. The archive symbol index refers to zero-based member positions.

* **Windows images and objects.** PE section numbers and COFF relocation symbol
  slots retain their native numbering. Sections report their file offset,
  stored bytes and virtual bytes. DLL records include the export identity,
  import libraries, import address slots, ordinals and forwarder names where
  available. AMD64 images expose exception ranges. Debug directories and
  base relocations retain their encoded addresses. AMD64 COFF objects group
  relocations under their owning section. A symbol may supply a recorded size.
  An inferred extent estimates the distance to the next symbol or section end.
  Aliases at one address share the same estimate.
* **PE file layout.** File gaps describe bytes outside the header and stored
  sections. Only the bytes required to reach the next file-alignment boundary
  are labelled alignment. Unattributed spans can contain other structures,
  including certificates, debug payloads and symbol tables.
* **ELF and Mach-O.** Image records include segments, sections, symbol tables
  and shared-library dependencies. ELF relocation tables identify their target
  section and symbol table. Mach-O bindings identify a segment and library
  ordinal. Export and compact-unwind records retain their encoded ranges.
* **POOKA and ENCL.** POOKA records link relocations to sections and symbols.
  ENCL records describe the entry point, stored segments, zero-fill size,
  chunk offsets and fixups.
* **WebAssembly.** Core version 1 modules, including wasm32-WASI output, expose
  section payload ranges, import module/name pairs, exports and defined function
  bodies. Function imports and definitions share the function index space.

Fields which can occupy the full unsigned 64-bit range use decimal strings
in JSON. An absent optional field means that information was unavailable.
