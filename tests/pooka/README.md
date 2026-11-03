# POOKA verification

```sh
./tests/pooka/run.sh /path/to/mehc
ENNUI_SDK=/path/to/Ennui/sdk ./tests/pooka/run.sh /path/to/mehc
ENNUI_ROOT=/path/to/Ennui ./tests/pooka/run.sh /path/to/mehc
ENNUI_ROOT=/path/to/Ennui sh tests/pooka/encl_decode_test.sh /path/to/mehc
```

The suite exercises the same object model through regular, expanded and
freeform encoding with both compiler backends. It includes a literal 24-byte
minimal-object golden, exact expanded/freeform offsets, every truncated prefix,
nested metadata, cyclic input rejection, ARM64 relocation boundaries, cross-object
linking, weak/strong definitions, unresolved symbols and ENCL data fixups.
It also builds and exercises `mob` and `mld`, including output preservation.
The tool checks link all three POOKA input layouts, including mixed-layout
inputs, and inspect actual `mld` images in all three ENCL revisions.

`encl_decode_test.sh` independently encodes valid and malformed executable
fixtures, checks every truncated prefix and verifies `mob` output on both
compiler backends. It covers legacy limits, larger revision-3 images, nested
opaque metadata, binary build identities and pointer fixup limits/uniqueness.
The decoder runs with zero-leak checks, including failures. Setting `ENNUI_ROOT`
also compares every fixture's acceptance with Ennui's actual loader.

`limits.meh` checks each layout's ID byte widths, u32/u64 BSS boundaries through
the full u64 maximum, the highest u32 power-of-two alignment, unsigned offset
rejection, 512 nested wrappers, shared subtrees and objects exceeding the former
64 MiB/4,096-chunk/262,144-record caps. Both backends run the structural cases
with a zero-leak check. Large byte/record cases run separately without the
tracker, whose bookkeeping dominates these high object counts.
`unit/main.meh` exercises sizing, aggregate promotion and overflow at the
u32/u64 boundaries without allocating multi-gigabyte buffers.

The existing linker family also covers chunked ENCL revision 3: mandatory
HEAD/BUID framing and odd padding, code around a page boundary, multi-page
data/BSS, 300 pointer fixups, shared-base instruction relocations and full u32
BSS without a backing allocation. Private size checks cover chunk overhead and
aggregate overflow without giant buffers. `mld --format encl3` is compared with
those fixtures; legacy output remains the default. SDK differential evidence is
recorded in the sibling benchmark checkout at `meh-bench/selfhost/results/encl3-2026-10-22/`.
Set `ENNUI_SDK` to compare each backend's complete revision 3 images with the
SDK linker. The helper reuses the generated fixtures and performs no builds.

The optional joint check uses Ennui's actual `EnclEntry` validator and canonical
ABI definitions, copied into a temporary project. It accepts the generated
ENCL v1 code-only and v2 data/BSS/fixup fixtures. Kernel source is never edited.

The field-range update passed the complete standalone suite on 19 October 2026
through native and LLVM output, including `mob`/`mld` integration. Its seed
compiler SHA-256 was
`e35a74fa94e5f7385dac66c39aea462aed4553b43e5594a3ec9f7f9587d44d0f`.
The optional Ennui checks below describe the initial module verification.

On 19 October 2026 the complete suite passed with native and LLVM output on
Darwin/arm64, LLVM 23.1.3. The full-runtime native suite reported zero leaked
objects. Separately, the linked two-object exit fixture passed Ennui's
`tests/encl_qemu_test.sh` at both tested offsets (0 and 0x200000), using QEMU's
Cortex-A76 model. Ennui's checkout revision was `4b9603aa5f6a39bab4a75d1bb4f566f816b161a2`.
The validator and ABI definition SHA-256 digests were:

```text
00c3875c8e51c8ac5ae54433f3831fc2341bceeb74f6c76002965d821415fe10  src/userspace/encl.meh
b5c96fc8346abc5da49466ab25a023646bd05223691eb820122210309a037b63  abi/contract.meh
```

This is functional integration evidence, not physical Pi performance or a
complete managed-runtime gate. Compiler/assembler POOKA output is separate work.
