# mld

Link POOKA objects into dependency-free ARM64 ENCL executables without an ELF
intermediate or a system linker.

On macOS ARM64, an invocation containing `-arch arm64` also accepts a limited
Apple linker dialect for Mach-O object and archive inputs. It supports
executable and dylib output, platform versions, entry and install names,
runtime search paths, dynamic lookup, `-force_load`, `-needed_library`, and
`-L`/`-l` searches for archives, dylibs and SDK text stubs, and `-F`/`-framework`
searches. `-Z` disables implicit library and framework directories while
preserving explicit `-L` and `-F` paths. It supports `-dead_strip` for supported object and archive inputs,
including initializer and terminator pointer sections. Strong thread-local
descriptors, initialised and zero-filled storage, and TLVP imports and exports
are supported. Compact and supported PC-relative DWARF frame records produce
runtime unwind tables for retained code. Weak-marked absolute symbols follow
Apple's strong-absolute rules, including duplicate diagnostics and visibility.
Debug inputs produce object-backed STABS maps for `dsymutil`; their DWARF stays
in the original objects. Generate
the dSYM before removing those objects or archives. `-x` removes ordinary
local symbols while retaining the maps. Unsupported personality/LSDA, weak TLS, TLS pointer/initialiser
and other section forms produce an error. Darwin output is ad-hoc signed by
default using the shared internal SHA-256 signer. `-adhoc_codesign` and
`-no_adhoc_codesign` select signing explicitly; the last choice wins.
Use the unsigned choice when another step will sign the image. Signing failures
fail the link before publishing the image. A native static compiler link
and its in-process debug/worker and `mob` builds pass; full hosted-linker parity
remains under development. Apple ld remains the compiler default.

`sh tests/object/macho_signing_test.sh /path/to/mehc` compares Apple/mld signing
choices for executables and dylibs on both compiler backends. It checks runtime
loading, deterministic re-signing, invalid inputs and independent signature hashes
through `mob`. A child sandbox denies external `codesign` while signed and
unsigned links both succeed; Apple's tool is used independently for verification.

`mehc install` and compiler packages include `mld` alongside the compiler.
It can also be built separately:

```sh
mehc build tools/mld/main.meh -o /tmp/mld
/tmp/mld --entry Entry --abi 1 -o program.encl entry.pook helpers.pook
```

For a minimal compiler-produced programme:

```meh
fn Entry() int64 { ret 42 }
```

```sh
mehc build entry.meh -T ennui/arm64 --cpu cortex-a76 --format pooka -o entry
mld --format encl3 --build-id example --entry mehfn.Entry --abi 2 -o entry.encl entry.pook
```

Omit `--format pooka` to emit revision 3 ENCL directly through the same linker.
To reproduce that output with `mld`, use `--format encl3 --build-id ID`, where ID
is the hexadecimal SHA-256 of the compiler-produced POOKA object. The compiler
uses LLVM to produce a temporary instruction object; conversion to POOKA and
ENCL linking are internal. This dependency-free path adds no startup wrapper,
runtime or ABI implementation. Compiler-produced ENCL retains minimum ABI 2
metadata. Debug information and native assembly assets are currently rejected.

Inputs may use any of the three POOKA layouts. Local, global and weak symbols
are resolved deterministically. Existing output files are rejected.

Legacy ENCL v1/v2 output permits at most 4 KiB each of
code and combined data/BSS, and at most 256 data-pointer fixups. Data requires
at least userspace ABI 2. Set `--abi 3` for programmes using ABI 3 operations.
Instruction relocations remain inside code; data pointers become loader
fixups. References needing text patching at load time fail with a diagnostic.
No managed runtime or shared-library support is implied.

Use `--format encl3 --build-id ID` for the SDK's chunked ENCL revision 3:

```sh
mld --format encl3 --build-id my-build --entry mehfn.Entry --abi 4 \
  -o entry.encl entry.pook
```

The build identity is an opaque, nonempty producer identity. Revision 3 permits
ABI metadata 1–4 and uses one page-aligned image base. Instruction relocations
can address data; the format's u32 lengths and available memory bound sizes
instead of legacy page/fixup limits. Section alignment cannot exceed 4096.
The default remains `--format legacy` for existing callers. The compiler's
explicit `--format encl` retains legacy output; its Ennui default is revision 3.
Ennui's canonical JSON and source files own names, constants and format rules.

The independent APIs are `pooka.Link` (legacy) and `pooka.LinkChunked`; see the
[POOKA specification](../../../meh-docs/formats/pooka.md) for encoding and relocation
rules. Ennui owns the executable and userspace ABI contracts.
