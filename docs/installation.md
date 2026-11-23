# Installing Meh

Links to meh-docs and meh-bootstrap are optional sibling-checkout references.
The packaged [quickstart](getting-started.md) is available independently.

This is the authoritative installation guide. Compiler distributions include
their matching standard library and shared Meh libraries.

## Source checkout

Bootstrapping stage 1 from C++ requires CMake 3.20 or newer, LLVM 23.1 or newer with Clang and LLD,
OpenSSL and zlib development files. Clang must support C++26. macOS builds
target macOS 15.0 or newer on ARM64 and Intel; `--macos-version` can select a
newer deployment target. External Darwin/ARM64 links resolve Apple ld directly from the selected
developer tools. Homebrew `lld` supplies an optional alternative.
`opt` and `llc` are used by the LLVM path, and `llvm-strip` by LLVM-backend
stripping. On macOS ARM64 and AMD64, supported pure native builds assemble
Meh and standalone assembly assets in process. Builds with an existing native
Darwin/ARM64 compiler do not require an external LLVM installation. SDK and
Apple-utility discovery uses native filesystem/metadata readers, honouring
`DEVELOPER_DIR`, `TOOLCHAINS` and `SDKROOT` without running `xcrun`,
`xcode-select` or `plutil`. Explicit `--sysroot` takes precedence over `SDKROOT`.
Explicitly selecting the system `/usr/bin/ld` launcher uses `xcrun --find ld`
once per build to resolve its actual selection, then invokes and fingerprints
that developer linker directly. Resolution failures are reported without fallback.
External-linker builds use Apple's `strip` and `dsymutil`.
Their executable identities enter the build cache only when needed.
Native executable and dylib links use the selected Apple SDK and
compiler-runtime files. Supported pure native builds use the in-process Mach-O
linker by default. It supports ordinary weak coalescing,
strong TLS, compact/DWARF runtime unwind records, retained symbols and
object-backed debug maps. `--strip=never`, `--debug-info` and `--profile-symbols`
are supported. With `--debug-info`, the in-process linker writes a dSYM
bundle with relocated DWARF and the same UUID as the linked image on both
architectures. See the [current support and verification status](../../meh-docs/darwin-arm64-backend.md).
In-process stripping and ad-hoc signing are implemented in Meh; external
`strip` and `codesign` are not required. Dylibs retain symbols by default and
honour `--strip always`. Links are signed after debug generation and stripping
by default. Ordered
`LinkFlags` such as `-Wl,-no_adhoc_codesign` and `-Xlinker -adhoc_codesign`
disable or re-enable signing. Unsigned links and static archives neither
require `codesign` nor include its identity in their cache keys.
Native AMD64 executables and dylibs also support compact unwind and DWARF
frames. On both architectures, pure Meh builds using `--runtime none` can
link and sign with the Meh compiler and macOS SDK data.
Other linker names and explicit paths, including `--linker=/path/to/mld`, remain
external selections; linker selection under `MEH_BACKEND=llvm` also remains
external. Native mixed builds can use Apple Clang or Homebrew Clang on macOS
and GCC or Clang on Linux.
Code generation defaults to native on macOS, Linux, FreeBSD and NetBSD for
ARM64 and AMD64, and on ARM64 Ennui.
Hosted native builds on Linux, FreeBSD and NetBSD ARM64 and AMD64 assemble assets
and link PIE executables and shared libraries in process by default.
FreeBSD release archives include both shared Meh libraries in `lib/`.
The packaged tools resolve them relative to `bin/`. The matching runtime-only
installer supports `MEH_PREFIX`.
The linker reads the loader, startup objects and libraries from the native
installation or `--sysroot`. For a cross build, pass a matching sysroot
and an explicit `-linux-gnu` or `-linux-musl` triple. Implicit native targets
use the compiler executable's ELF interpreter to select libc.
Linux scalar programmes built with `--runtime none` can emit a self-contained
ELF executable directly on ARM64 and AMD64, including initialised globals and
zero-fill storage. On Linux ARM64, `--runtime none --linker=mld` also supports
standalone assembly inputs in stripped executables.
Cross-builds need matching target sysroots. Select `MEH_BACKEND=llvm` explicitly
for code generation through LLVM, including when a requested option is
unavailable on the native backend. The stage-1 bootstrap uses `llvm-mc`.
Stage 2 uses its `object` and `ar` modules
for symbol inspection and archives. The stage-1 bootstrap also needs
`llvm-nm` and `llvm-ar`; the legacy runtime archive script needs `llvm-ar`.
Bootstrap Apple debug bundles use LLVM `dsymutil`.

Set `MEH_LLVM_PREFIX` to an LLVM installation when needed. `--cc` and `--cxx`
select C/Objective-C and C++/Objective-C++ compilers, overriding `CC`/`CXX`.
Native builds use `cc` from PATH by default for local macOS and Linux targets.
If you leave the C++ driver unset, native builds use the chosen C driver's
C++ frontend and link the platform C++ standard library. Selected drivers
must accept the required target, SDK or sysroot, and compile arguments.
Explicit tool choices never fall back.
Run `mehc doctor` after building to inspect resolved paths and versions.
See [toolchain prerequisites](#toolchain-prerequisites) and [cross builds](#cross-builds).

Frozen bootstrap generations and their required stdlibs live under
[`../meh-bootstrap/`](../../meh-bootstrap/README.md). An existing working compiler can build
and install the checkout directly:

```sh
mehc install
```

For a fresh bootstrap without an installed compiler:

```sh
../meh-bootstrap/start.sh
../meh-bootstrap/mehc install
```

On macOS, add `--macos-version 15.0` when building with a frozen or older
compiler, including an older installed compiler. Their defaults predate the
current minimum and must be selected explicitly.

The no-argument script builds only frozen generations, leaves the latest at
`../meh-bootstrap/mehc` and keeps intermediate products in `../meh-bootstrap/build/`. It never
installs or builds live root sources. See [snapshot provenance](../../meh-bootstrap/SNAPSHOT.md)
and the [backend guide](../../meh-docs/darwin-arm64-backend.md).

Set `MEH_BOOTSTRAP_ROOT` for a non-sibling checkout. Set `MEH_PREFIX` to choose the installation prefix. LLVM's installation
directory is used for build tools only; it is not an installation destination.
For a regular user, an unset compiler prefix is `$HOME/.local/meh`; a root
install defaults to `/usr/local/meh`. Set `MEH_PREFIX` to an exact alternative Meh
root, such as `/opt/meh`.

The compiler distribution contains `bin/`, `lib/`, `docs/` and `stdlib/` beneath
the selected prefix; `README.md` lives in `docs/`, and `lib/` holds the shared
runtime and standard library.

The current shared-library metadata uses ABI 9. Rebuild the shared runtime,
standard library and other Meh shared libraries with the current compiler;
older ABI providers are rejected before their interface tables are read.
For the native AMD64 default, rebuild and install the runtime and standard
library together so both providers use the checked native calling convention.
When starting from a compatible ABI 8 compiler, build a static driver first,
then let that driver rebuild and install the complete distribution. From the
checkout root:

```sh
bootstrap_dir=$(mktemp -d)
mehc build mehc/ --static-runtime --static-stdlib -o "$bootstrap_dir/mehc"
"$bootstrap_dir/mehc" install .
rm -rf "$bootstrap_dir"
```

The repository distribution installs `mehc`, `mehshape`, `meh-tools`, `mld` and `mob`
in `bin/`. Invoking install or package from the compiler's `mehc/` directory
uses this same distribution plan. Ordinary compiler self-builds retain their
single-target plan, so an explicit `-o` still names the compiler. Plans with
several targets reject a single `-o` override before compiling any target;
omit the override to build their complete output set.

```sh
export PATH="$HOME/.local/meh/bin:$PATH"
```

For ordinary projects, one root `mehkfile` declares all local outputs. Its
project policy covers version, package content, package formats and independent
`bin/`, `lib/` and share-category installation roots; target handles own
sources and build policy. The default destinations are `bin/`, `lib/`,
`share/<project>/docs/` and `share/<project>/`; scripts retain their declared
relative path below the share root. A plain source directory still builds one
inferred binary, but cannot be installed or packaged declaratively.
Implicit declarative archives are written to
`dist/<project>-<source-version>-<os>-<arch>.<format>`, using the Git-derived
source version without its leading `v`; `mehc package --output path` writes to
that exact caller-selected path instead.

`mehc ver` reports the compiler version. Use `--stdlib <path>` when selecting a
source tree or external standard library. A Git worktree derives its version
from its tag; installed module directories require a manifest naming
`grimdork.net/stdlib/<module>` and its `latest` version.

```json
{
  "name": "grimdork.net/stdlib/json",
  "latest": "v1.0.0"
}
```

The bootstrap and self-hosted compilers use different code generators, so
their binaries are not expected to be the same size or byte-identical. A size
change of more than 10% during the stage1→stage2 hand-off is nevertheless a
useful warning sign: check that the optimisation and linker flags were
propagated consistently. The first self-hosted descendant may need one more
generation to converge; the final two consecutive self-hosted generations
define the fixpoint and must be byte-identical.

## Release packages

Release archives contain one `meh/` tree:

```text
meh/
  bin/       compiler and tools
  lib/       shared runtime and standard library
  docs/      README, build/install quickstart and installation guide
  stdlib/    standard library modules
```

Homebrew may prefix this layout (normally `/opt/homebrew/bin`). Add the
package's `bin` directory to `PATH` if necessary.

Extract the archive into the chosen parent directory and add `meh/bin` to
`PATH`. For example, for a release extracted below `$HOME/.local`:

```sh
tar -xzf meh-v<version>-<os>-<arch>.tar.gz -C "$HOME/.local"
export PATH="$HOME/.local/meh/bin:$PATH"
mehc --version
```

The macOS installer offers replacement of an existing installation. Removal
uses `meh-uninstall`: without arguments it previews removal; `--force`
confirms it. Release construction is covered by [RELEASING.md](../../meh-docs/RELEASING.md).
Use [Getting started](getting-started.md) after installation.

## Rebuilding the compiler

With a working self-hosted `mehc` on `PATH`, run from the repository root:

```sh
mehc build mehc --stdlib "$PWD/stdlib" --static-runtime --static-stdlib --force
./mehc/mehc build mehc --stdlib "$PWD/stdlib" --static-runtime --static-stdlib --force
```

Both commands evaluate `mehc/mehkfile`, building only the compiler with its
balanced release policy. The second uses the first build's compiler on the
same sources. Static Meh libraries make the resulting `mehc/mehc` independent
of shared Meh library search paths. Save a copy of the working seed before
replacing it. Set `MEH_CACHE_DIR` to a temporary directory for an isolated
build cache; `--force` forces compilation even when an output exists.

For compiler development, pass `--cache-compiler-epoch VALUE` with the same value
across builds you expect to produce compatible artefacts. Use a separate
`MEH_CACHE_DIR` for that experiment and change the epoch when modifying
compilation semantics or artefact formats. By default, the running compiler's
identity is part of the compilation cache key. Source, target, tool and
provider inputs are checked in either mode.

Hosted native AMD64 builds with local standard-library code reuse the
relocatable Meh object when switching system linkage or stripping. The
linker still runs with the requested settings. Builds with different Meh
runtime or standard-library bindings can require different generated code.

## Toolchain prerequisites

- **Linux**: install the target development libraries. Install GCC or Clang
  and a compatible linker for mixed and fully static system builds. Install
  LLVM and LLD for the LLVM backend or stage-1 bootstrap.
- **macOS**: install Apple's command-line tools for native builds.
  Install Homebrew `llvm` and optionally `lld` for the LLVM backend, bootstrap
  or explicit LLD builds. LLD may be packaged separately from LLVM.
- **FreeBSD**: use the matching 15.1 system files and development libraries.
  Install LLVM and LLD for explicit LLVM and external LLD builds.
- **NetBSD**: use the matching 11.1 system files and development libraries.
  Install LLVM and LLD for explicit LLVM and external LLD builds.
- **OpenBSD**: use LLVM, LLD and the target development libraries.

`--cc NAME` and `--cxx NAME` select the C/Objective-C and C++/Objective-C++
compilers and override `CC` and `CXX`. Names resolve through `PATH`; executable
paths, including paths containing spaces, are accepted as one argument.
On local native macOS and Linux targets the default driver is `cc`. You can
use `CXX` to select a separate C++ driver. Cross-builds require a driver and
sysroot compatible with the target. The LLVM backend selects its own IR
compiler and link driver.

| Target format | External linker |
|---|---|
| ELF (Linux/BSD) | System driver's linker or `ld.lld` |
| Mach-O (macOS) | Apple `/usr/bin/ld` on macOS; `ld64.lld` on other hosts |
| COFF (Windows) | `lld-link` |
| WebAssembly | `wasm-ld` |

`--linker NAME` or `--linker /path/to/tool` overrides the default and accepts
compatible executable wrappers without filename or version-brand requirements.
The in-process linker is the default for supported hosted macOS, Linux,
FreeBSD and NetBSD ARM64 and AMD64 builds. It accepts objects from the configured
foreign compiler. The bare `--linker=mld` selector requests it explicitly.
Fully static system links and LLVM builds use external tools by default.
An explicit executable path, including a path to `mld`, remains an external
linker. Other selections must accept the target's command-line dialect and
produce its output format (Apple arguments and Mach-O for Darwin). External
linker paths are passed explicitly to the link driver; a failed selection never
falls back.
Musl and toolchain plugins supply headers, CRT objects and libraries, while
the selected tools perform compilation and linking. Use `--sysroot` to specify
those target libraries explicitly. Mixed Linux builds can use GCC or Clang
with a matching target sysroot.
Missing tools are diagnosed before build-cache reuse, and selected tool paths
and executable contents contribute to cache fingerprints. `mehc check` stays independent
of native build tools. `mehc doctor` reports resolved tool paths and versions.

The standalone `scripts/wasm-build.sh` uses Clang and `wasm-ld` and requires
`WASI_SYSROOT` to point to a WASI SDK sysroot containing wasi-libc. SDK discovery,
general shell utilities and signing tools remain platform tools.

## Cross builds

Select a target with `-T os/arch` or a raw LLVM triple. Synonyms such as
`darwin/aarch64` and `macos/arm64` select the same target. Hosted cross builds
keep shared Meh libraries by default; they do not implicitly choose a static
system link. Supply compatible target providers or embed both Meh libraries
with `--static-runtime --static-stdlib`.

Install a sysroot explicitly or select a checksum-verified toolchain plugin:

```sh
mehc tool list
mehc tool install
mehc tool install toolchain.aarch64-linux-musl
mehc doctor -T aarch64-unknown-linux-musl
mehc build hello.meh -T aarch64-unknown-linux-musl
```

The interactive installer lists available and installed components. Pass an
ID for scripting or `--reinstall` to fetch and verify a fresh copy before
replacing an installation. The Linux musl plugins for AArch64 and x86-64 use
Alpine's musl packages. Meh's ELF reader and writer prepare their CRT objects
during installation.
An explicit musl triple discovers the installed sysroot. Use `--sysroot` to
select a different one. FreeBSD plugins are `toolchain.freebsd-arm64` and
`toolchain.freebsd-amd64`.

`mehc tool install toolchain.wasm32-wasi` installs the WASI SDK for the physical
host on ARM64 and x86-64 macOS and Linux. It uses the system `tar` to extract the
verified archive. The installation manifest records the host and SHA-256.

`mehc doctor -T os/arch` builds a target link probe; `--static` also verifies
that the probe is statically linked. A non-host target without a sysroot is
reported as unverifiable; an unusable supplied toolchain fails the check.

A comma-separated target list builds each target with a canonical output
suffix, using `-o` as a common base:

```sh
mehc build hello.meh -T darwin/arm64,linux/arm64 -o hello
# hello-darwin-arm64 and hello-linux-arm64
```

## Shared Meh libraries and static modes

Hosted builds select matching `libmeh_runtime` and `libmeh_std` from one
directory. Loader search variables are consulted first, then the output
directory and its sibling `lib/`, then sysroot `lib/` and `usr/lib/`. Native
targets additionally search the compiler directory, its sibling `lib/` and
system library directories. The selected provider directory becomes a run
path. Providers must match the target, ABI, compiler version and diagnostic
policy; an incompatible selected pair produces rebuild guidance.

Ordinary builds require existing providers and report an error if none match.
Compiler distribution plans and cross-target declarative plans generate providers. Explicit diagnostic modes
can build missing optional `_full` or `_leak` providers in the user cache.
Cross builds cannot use host providers of a different target.

```sh
mehc build hello.meh                       # shared runtime and stdlib
mehc build hello.meh --static-stdlib       # embed stdlib, share runtime
mehc build hello.meh --static-runtime --static-stdlib
mehc build hello.meh -T linux/arm64 --static-native
mehc build hello.meh -T linux/arm64 --static
```

`--static` embeds both Meh libraries and links native system libraries
statically. It needs static target libraries and is unsupported on macOS.
`--static-native` keeps the Meh libraries shared and requires musl static
system libraries. A shared stdlib requires a shared runtime:
`--static-runtime` must be paired with `--static-stdlib`.
`--shared-runtime external` selects the default runtime choice;
`--shared-runtime embedded` also requires `--static-stdlib`.

Projects building several platforms can use `OutputDir("build")` to separate
generated providers under `build/<platform>-<arch>/`. See the
[mehk reference](../../meh-docs/reference/mehk.md) for output and target policy.

## Freestanding AArch64 kernels

The first freestanding target is `none/arm64`, also accepted as the raw LLVM
triple `aarch64-none-elf`. It has no hosted C or Meh runtime, libc, pthreads,
normal startup code or dynamic loader. The kernel supplies `_start` and any
platform support in assembly; a Meh `fn main()` is neither required nor
allowed.

Build a source file directly with a linker script:

```sh
mehc build kernel.meh --freestanding -T none/arm64 \
    --linker-script kernel.ld --entry _start -o kernel --format elf,raw
```

The output stem produces `kernel.elf` and, when requested, `kernel.img`.
The `gzip` format writes a deterministic gzip archive of the validated raw
image to `kernel.img`; it is intended for a separate declarative target so the
ordinary ELF and raw image remain unchanged.
`--kernel` is an alias for `--freestanding`; `--format elf` is the default.
The raw image is generated from the validated linked ELF. Startup assembly is
selected with `@asm none/arm64 "start.S"` (or the raw triple) and calls ordinary
Meh functions using their `mehfn.<name>` symbols, for example
`mehfn.KernelMain`.

Freestanding builds require `--linker-script` and default to `--runtime none`.
The in-process ELF linker reads a GNU-style subset. It supports `ENTRY`,
`SECTIONS`, exact input names and trailing wildcards, `KEEP`, `/DISCARD/`,
`NOLOAD`, location-counter assignments, `ALIGN`, and linker-defined symbols.
`PHDRS` can assign output sections to explicitly flagged `PT_LOAD` and
`PT_GNU_STACK` headers. Align sections in different load segments to separate
pages. An explicit `--entry` overrides `ENTRY`, and the default is `_start`.
Every live input section must match an output section. Unsupported directives
are diagnosed. An explicit external linker can handle scripts using a broader
GNU dialect.
`--runtime basic` builds and links natively with heap-free Arm64 byte-copy
and local-fatal support. Plain scalar and nested record values use stack
storage, including caller-owned storage for owned results. The script needs
no heap linker symbols. Classes and managed aggregate fields are rejected.
`--runtime minimal` links a small Arm64 allocator and byte-routine object; its
linker script must provide `__meh_heap_start` and `__meh_heap_end`. They
reject hosted modules, top-level executable statements, `@link`, native C/C++
sources, sanitizers and shared or full runtime options. Unsafe Arm64 cache,
system-register, symbol-address and function-placement facilities are available
for these builds; no Raspberry Pi-specific compiler behaviour is implied.

The experimental native amd64 backend also accepts `none/amd64` ELF builds
with user-owned `_start` assembly and a linker script. Select it explicitly with
`MEH_BACKEND=amd64-native`. Its scalar `--runtime minimal` path emits a native
16-byte-aligned bump allocator for `rawAlloc`, with no-op `rawFree`, when used.
The script must provide `__meh_heap_start` and `__meh_heap_end` for allocation;
the initial heap start is rounded up to 16-byte alignment. Exhaustion or address/
size overflow traps before advancing the cursor. Allocation is safe across
concurrent callers; free does not reclaim storage. Zero-size allocation returns
the current aligned cursor, which may equal the heap end.
This bounded path has no automatic startup, hosted runtime or owned values;
`--runtime none` rejects allocation. Unused allocation support adds no helper or
heap requirement. Existing Linux scalar executables retain their direct writer.

Native amd64 freestanding `--runtime basic` and `--runtime minimal` also provide byte
routines through these existing extern declarations:

```meh
extern fn memcpy(destination:uint64,source:uint64,count:uint64) uint64
extern fn memmove(destination:uint64,source:uint64,count:uint64) uint64
extern fn memset(destination:uint64,value:int32,count:uint64) uint64
extern fn memcmp(left:uint64,right:uint64,count:uint64) int32
```

Addresses and lengths use words; `memset` takes a C `int`, and `memcmp` returns
a C `int`. Copy, move and fill return the destination address; comparison uses
unsigned bytes and returns a negative, zero or positive result. Move handles
overlap in either direction. Zero-length calls access no memory. Helpers use
native byte instructions and need no heap; `basic` rejects allocation. These
are internal implementations selected from analysed declarations, not general
foreign calls. Runtime none, other prototypes and unrelated extern calls retain
their existing unsupported boundary. Automatic startup remains subsequent work.

Native amd64 `--runtime basic` also supports flat plain-struct locals with
`int64`, `uint64`, `bool` and `float64` fields. Constructors zero unspecified
fields; local assignments copy values independently. Field reads, assignments
and compound assignments preserve analysed bindings and lexical shadowing.
Initializer expressions run once in source order before replacing a value, so
reconstruction can read its old fields safely.

These records use typed frame homes within the existing stack bound; they do
not expose an addressable layout or record ABI. The 30-word frame limit counts
fields, scalar locals and temporary/argument staging. Record parameters,
returns, globals, nesting, methods, unions, variants, address-taking and bare
uninitialised record locals remain unsupported. Runtime none/minimal retain
their preceding record boundary; minimal heap allocation semantics are a
separate extension. Branch-merged bindings must have a consistent record type.
