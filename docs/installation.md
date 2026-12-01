# Installing Meh

Links to meh-docs and meh-bootstrap are optional sibling-checkout references.
The packaged [quickstart](getting-started.md) is available independently.

This is the authoritative installation guide. Compiler distributions include
their matching standard library and shared Meh libraries.

## Source checkout

Building from source requires a compatible native `mehc`. macOS builds
target macOS 15.0 or newer on ARM64 and Intel; `--macos-version` can select a
newer deployment target. External Darwin/ARM64 links resolve Apple ld directly from the selected
developer tools. Homebrew `lld` supplies an optional alternative.
On macOS ARM64 and AMD64, supported pure native builds assemble
Meh and standalone assembly assets in process. Unsupported assembly is an
error. Pass `--cc` to assemble standalone assets with a specific external
driver. SDK and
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
Other linker names and explicit paths, including `--linker=/path/to/mld`,
select external tools.
Code generation defaults to native on macOS, Linux, FreeBSD and NetBSD for
ARM64 and AMD64, and on ARM64 Ennui.
Hosted native builds on Linux, FreeBSD and NetBSD ARM64 and AMD64 assemble assets
and link PIE executables and shared libraries in process by default.
With `--debug-info`, the hosted ELF linker keeps DWARF in file-only
sections and resolves source locations from both Meh and linked native
objects, including zlib-compressed debug sections in static archives.
Linux release archives and runtime bundles use musl. Install the matching
musl loader at `/lib/ld-musl-aarch64.so.1` for ARM64 or
`/lib/ld-musl-x86_64.so.1` for AMD64.
Hosted builds also need musl startup objects. On Debian, the `musl-dev`
package supplies these objects. An installed Meh musl sysroot also supplies them.
Linux and FreeBSD release archives include both shared Meh libraries in `lib/`.
The packaged tools resolve them relative to `bin/`. The matching runtime-only
installer supports `MEH_PREFIX`.
The linker reads the loader, startup objects and libraries from the native
installation or `--sysroot`. For a cross build, pass a matching sysroot
and an explicit `-linux-gnu` or `-linux-musl` triple; dynamic ELF cross-builds
without `--sysroot` use synthetic startup and shared-library stubs. Implicit native targets
use the compiler executable's ELF interpreter to select libc.
Linux scalar programmes built with `--runtime none` can emit a self-contained
ELF executable directly on ARM64 and AMD64, including initialised globals and
zero-fill storage. On Linux ARM64, `--runtime none --linker=mld` also supports
standalone assembly inputs in stripped executables by default.
Cross-builds need matching target sysroots. LLVM code generation and
`mehc emit-ir` are reserved for experimental WASI builds.
Run `mehc doctor` after building to inspect resolved paths and versions.
See [toolchain prerequisites](#toolchain-prerequisites) and [cross builds](#cross-builds).

A compatible release binary or working compiler can build and install the
checkout directly:

```sh
mehc install
```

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
With `meh-bootstrap` beside this checkout, run from the checkout root:

```sh
./scripts/bootstrap.sh
```

The script builds a temporary compiler before installing. Use `--prefix PATH`
to choose the install location or set `MEH_STAGE1` to use another seed compiler.

The repository distribution installs `mehc`, `meh-tools`, `mld`, `mob`, `mehdoc`, `mehlange`, `mehdep`, `mehprof`
and `mehloc` in `bin/`. Use `mehloc` to count lines of Meh source.
Invoking install or package from the compiler's `mehc/` directory
uses this same distribution plan. Ordinary compiler self-builds retain their
single-target plan, so an explicit `-o` still names the compiler. Plans with
several targets reject a single `-o` override before compiling any target;
omit the override to build their complete output set.

```sh
export PATH="$HOME/.local/meh/bin:$PATH"
```

Use `mehc shape -p -` to format stdin and `mehc shape --lint --check PATH` to check for semantic warnings. Inspect executable metadata with `mob --json FILE`, render checked API documentation with `mehdoc --format html PATH`, and explore a `mehc build --record FILE` capture with `mehdep --why FUNCTION FILE`. Use `mehprof CAPTURE` to read CPU, memory and coroutine captures.

Use `mehc test --allocations PATH` for allocation budgets, `--replay SEED` for a failing property or fuzz case, and `--coverage FILE` for Darwin ARM64 function coverage. Save repeated benchmark samples with `mehc bench --observations FILE PATH` and compare two files with `mehc bench compare BEFORE AFTER`.

Use `mehc build --locked` to preserve dependency versions and `--offline` to
build from verified cached releases and local aliases. Inspect the dependency
graph and its documentation with `mehc module list --json`. Use
`mehc module init example.com/group/name` to create a manifest and
`mehc module dist --list` to list releasable tags.

`mehc docs --format json PATH` renders checked API documentation.
`mehc docs exports FILE` prints the legacy export inventory.
`mld --help` lists the `macho`, `pe` and `pooka` linker modes and
each has its own help. The legacy Apple linker argument form remains
available for external drivers.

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
that exact caller-selected path instead. Select the archive with
`--archive-format`. Use `--image-format` for freestanding build images.
An existing unrelated archive requires `--force`.

Install a prebuilt target with `mehc install --from-artifact FILE --prefix PATH .`.
Use `mehc tool status --path ID` to resolve an installed component's current
directory. Reinstallation leaves the previous toolchain generation available
to builds that already selected it.

`--runtime` selects runtime capabilities. `--runtime-link` and
`--stdlib-link` select embedded or external providers, and `--system-link`
selects static or dynamic system linking where the target supports it.
`mehc plan --json` displays resolved policy and the build cache root.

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

`./package` produces gzip-compressed tar archives for macOS, Linux and
FreeBSD. It produces ZIP archives for Windows amd64 by default, and accepts
`--format tgz` to produce a Windows tarball. Both formats contain one
`meh/` tree:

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
mkdir -p "$HOME/.local"
tar -xzf "meh-<version>-<os>-<arch>.tgz" -C "$HOME/.local"
export PATH="$HOME/.local/meh/bin:$PATH"
mehc --version
```

Use the signed installer for your Mac's native architecture on macOS 15 or
later. It shows the incoming and installed versions before replacing
`/usr/local/meh` and adds its `bin` directory through `/etc/paths.d/meh`.
Open a new login shell to pick up the PATH change. Run
`sudo /usr/local/meh/bin/meh-uninstall --force` to remove the installation,
its PATH entry and its receipt. Release construction is covered by [RELEASING.md](../../meh-docs/RELEASING.md).
Use [Getting started](getting-started.md) after installation.

## Shell completion

In Bash, enable completion for the current session with:

```bash
eval "$(mehc completion bash)"
```

In Zsh, initialise the completion system before sourcing the script. If your
shell configuration already runs `compinit`, only the last line is needed.

```zsh
autoload -Uz compinit
compinit
source <(mehc completion zsh)
```

Press Tab after `mehc build src/ --st` to see flags such as `--static`.
After `mehc package --format `, Tab offers package formats such as `zip`.
The shell gets these suggestions from the loaded script without starting `mehc`.

To keep completion across sessions, generate the file for your shell once:

```sh
mkdir -p ~/.config/mehc
mehc completion bash > ~/.config/mehc/completion.bash  # Bash
mehc completion zsh > ~/.config/mehc/completion.zsh    # Zsh
```

Add `source ~/.config/mehc/completion.bash` to `~/.bashrc`, or add
`source ~/.config/mehc/completion.zsh` to `~/.zshrc` after `compinit`.
After upgrading `mehc`, rerun the generation command for your shell and
source the refreshed file or open a new shell.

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

To build the repository from the frozen v0.78.0 compiler without installing,
run from the checkout root.

```sh
./scripts/bootstrap.sh --build
```

On macOS ARM64 the frozen compiler can crash while compiling the automatic
shared runtime. The bootstrap script builds the first compiler with the full
embedded runtime and selects the host sources before handing off to the
current compiler. Use `./scripts/bootstrap.sh --build-only PATH` to keep
only the first compiler at a path of your choice.

By default, compilation cache entries are keyed to the running compiler.
Pass `--cache-compiler-epoch VALUE` to replace that identity with an explicit
epoch across compiler rebuilds. Change the epoch when the new compiler should
regenerate code. Source, target, tool and provider inputs are checked in either mode.

An up-to-date target reports `up to date (cached)` and keeps its output in
place. After an edit, native builds can reuse parsed files, checked function
bodies, generated code and assembly objects. Changes to inlined callees,
record layouts or included assembly can also require rebuilding their callers
or consumers. Use `--record FILE` to see which stages ran.

Hosted native AMD64 builds with local standard-library code reuse the
relocatable Meh object when switching system linkage or stripping. The
linker still runs with the requested settings. Builds with different Meh
runtime or standard-library bindings can require different generated code.

Single-file builds protect the primary output unless Meh recognises its
contents or you pass `--force`. Builds apply the same protection to assembly,
headers and dSYM files. Identical companion files can stay in place. Use
`--force` once to adopt an older companion whose contents need to change.

Meh stores output ownership records in the artefact cache (`output-owners/`),
so it can recognise protected outputs and their companions on rebuild and clean.
Normal and debug builds share the same publication lock. Recover any
retained publication journal for an output before rebuilding to that path.

## Toolchain prerequisites

- **Linux** uses the target development libraries. Mixed builds and fully
  static system links can also require a compatible C driver and linker.
- **macOS** uses the SDK from Apple's command-line tools or Xcode.
- **FreeBSD**: use the matching 15.1 system files and development libraries.
- **NetBSD**: use the matching 11.1 system files and development libraries.

`--cc NAME` and `--cxx NAME` select the C/Objective-C and C++/Objective-C++
compilers and override `CC` and `CXX`. Names resolve through `PATH`; executable
paths, including paths containing spaces, are accepted as one argument.
The C driver defaults to `cc`. When no C++ driver is selected, the compiler
uses the chosen C driver's C++ frontend and links the platform C++ standard
library. Cross-builds require a compatible driver and sysroot when using
external tools.

The built-in Mach-O linker retains Objective-C registration metadata during
dead stripping and generates the selector-specific message stubs used by Clang.
With `-dead_strip_dylibs` it removes unused dynamic dependencies and retains
libSystem, re-exports and libraries marked with `-needed_library`.

| Target format | External linker |
|---|---|
| ELF (Linux/BSD) | `ld` or the system driver's linker |
| Mach-O (macOS) | Apple `/usr/bin/ld` on macOS; `ld64.lld` on other hosts |
| COFF (Windows) | `lld-link` |
| WebAssembly | `wasm-ld` |

`--linker NAME` or `--linker /path/to/tool` overrides the default and accepts
compatible executable wrappers without filename or version-brand requirements.
The in-process linker is the default for supported hosted macOS, Linux,
FreeBSD and NetBSD ARM64 and AMD64 builds. It accepts objects from the configured
foreign compiler. The bare `--linker=mld` selector requests it explicitly.
If the built-in linker or assembler cannot handle an input, the compiler
tries the external linker selected by `LD` or the platform default, or an
external assembler through `CC` or `cc`. Fully static system links can
require external tools. Set `MEH_EXTERNAL_TOOLS=deny` to require in-process
build tools for native targets.
An explicit executable path, including a path to `mld`, remains an external
linker. Other selections must accept the target's command-line dialect and
produce its output format (Apple arguments and Mach-O for Darwin). External
linker paths are passed explicitly to the link driver; a failed selection never
falls back.
Musl and toolchain plugins supply headers, CRT objects and libraries, while
the selected tools perform compilation and linking. Use `--sysroot` to specify
those target libraries explicitly.
Missing tools are diagnosed before build-cache reuse, and selected tool paths
and executable contents contribute to cache fingerprints. `mehc check` stays independent
of native build tools. `mehc doctor` reports resolved tool paths and versions.

The standalone `scripts/wasm-build.sh` uses a WASI-capable `CC` or `cc`,
LLVM's `llc` and `LD` or `wasm-ld`. It requires
`WASI_SYSROOT` to point to a WASI SDK sysroot containing wasi-libc. SDK discovery,
general shell utilities and signing tools remain platform tools.

`mehc emit-ir --sanitize=address` runs LLVM's AddressSanitizer pass with
`opt`. Linking the resulting IR requires a compatible target ASan runtime.
Native address checks cover memory regions poisoned by the ASan runtime.

On Linux AMD64 with the checked hosted runtime, coroutines can call ordinary
C functions with scalar, string, error and scalar-list arguments. C calls
execute synchronously on the host thread stack. Managed arguments stay live
while subsequent arguments are evaluated and until the call returns.
Results may include several scalars, strings or errors. Cancellation is
observed at Meh scheduling boundaries, including during argument evaluation.

## Cross builds

For a Windows AMD64 console executable, run

```sh
mehc build main.meh --target windows/amd64 --runtime none -o main.exe
```

Direct private Meh calls in these builds can return multiple scalar results.
Runtime-free code can also use the private Meh one-word callback convention
for seekable I/O. The IFF and ENBU wire readers support mapped and seekable
sources and can use stack-allocated scratch records.

For a GUI executable, set `LinkFlags("release", "/SUBSYSTEM:WINDOWS")`
on its project target. The Windows loader uses the GUI subsystem and
Meh still starts at the programme's ordinary `main`. To set a subsystem
version, use a value such as `/SUBSYSTEM:WINDOWS,6.2`. Standalone links
can use `mld --pe --subsystem windows --entry entry`.

Meh assembles and links pure Windows cross-builds in process. The same target
supports declarative static `.lib` archives and `.dll` outputs with companion
import libraries. Win64 scalar C calls and exports support mixed integer and
floating-point arguments, including stack arguments. Mixed C/C++ inputs use
Clang via `--cc` or `--cxx`. Select an SDK with `--sysroot`, or use
`WindowsSdkDir` and `WindowsSDKVersion` in a Windows developer environment.
The compiler looks for versioned SDK headers and AMD64 import libraries and
accepts the developer environment's `INCLUDE` and `LIB` search paths. Use
`mld --pe --help` to link COFF objects and libraries directly. The import
library produced by `mld --pe --dll` supports both function and data exports.
Windows `LinkFlags` accept explicit COFF archives with either a `.lib` or
`.a` extension.
Use `/WHOLEARCHIVE:library` to include all object members of one archive,
or `/WHOLEARCHIVE` for all explicitly supplied archives. The standalone
linker takes `--whole-archive-library library` or `--whole-archive`.
Use `/INCLUDE:symbol` to require an exact COFF symbol and load its archive
member if needed. The standalone linker takes `--include symbol`.
Use `/ALTERNATENAME:name=fallback` to resolve a symbol through a fallback
after searching for a definition of the original name. The standalone
linker takes `--alternate-name name=fallback`.
Use `/MERGE:from=to` to combine output sections. The standalone linker
takes `--merge from=to`. Groups with different COFF characteristics can
retain the same PE section name. An unqualified merge name selects the
first matching group in COFF subsection order. Sections used by PE
directories, such as `.pdata`, `.rsrc` and `.tls`, retain a single group.
Use `/BASE:address[,size]` or `mld --pe --base address[,size]` to set the
preferred image address. Use a multiple of 64 KiB. A module definition's
`BASE` takes precedence. A size smaller than the linked image triggers a
warning. Windows can still relocate the image at load time.
Use `/MANIFEST:EMBED[,ID=number]` to generate an embedded manifest for a
Windows executable or DLL. The default resource IDs are 1 and 2,
respectively. Repeat `/MANIFESTDEPENDENCY:` with a quoted assembly identity
to add dependencies. Use `/MANIFEST:NO` to suppress generation.
The standalone equivalents are `--manifest` and `--manifest-dependency`.
Link a `.res` file directly to supply an authored manifest and its XML.
Use `/LIBPATH:directory` to add a search directory, `/DEFAULTLIB:name`
to name a library searched before object-file defaults, and
`/NODEFAULTLIB[:name]` to suppress all or selected defaults. Explicit
libraries retain priority. `/DISALLOWLIB:name` acts as a named
`/NODEFAULTLIB` in project linker flags and COFF object directives.
Default-library directives support quoted paths and both Windows path
separators. Relative references use the library search directories, and
cache replay confines qualified lookups to those directories.
A qualified `/NODEFAULTLIB` also excludes a bare-name default when both
references resolve to the same archive.
A bare `/DEFAULTLIB:vendor.lib` can resolve `libvendor.a` after the linker
checks all search directories for `vendor.lib`. Qualified references use
the requested name. `/NODEFAULTLIB` accepts either spelling for the GNU
archive fallback.
Use `--export 'name=target,@ordinal,NONAME'` for an ordinal-only alias.
The linker also reads `ENTRY`, `EXPORT`, `INCLUDE` and `FAILIFMISMATCH` directives
from COFF objects and supports forwarded exports. It accepts
`INFERASANLIBS` and `INFERASANLIBS:NO` as compatibility hints.
Supply sanitizer runtime libraries explicitly when linking instrumented
objects. The linker keeps private COMDAT groups local to their input
object and compares raw section bytes for `EXACT_MATCH`. MinGW unwind
sections with implicit COMDAT associations follow the selected function.
Discardable DWARF sections keep their full
names for debuggers, including when the executable also has profile symbols.
Build Windows AMD64 targets with `--debug-info` to embed DWARF function names
and source lines in PE executables and DLLs. The same option adds DWARF to
COFF objects and static libraries.

When a foreign object declares a function or data symbol as `dllimport`
and its definition is already part of the same image, the linker resolves
the import through a relocatable local pointer.

A COFF weak alias can satisfy a reference ahead of an implicit system import.
A selected import library member or an explicit COFF library-search request
can supply the import instead.

To link against a foreign AMD64 DLL directly, pass its path to `mld --pe`
or put it in the Windows target's `LinkFlags`. The linker imports referenced named
exports using the module name from the DLL's export directory. Use
`dllimport` for data in MSVC-style objects. An import library can map a
public symbol to an ordinal-only export.

Long-format GNU import libraries can expose the legacy `___imp` spelling
alongside `__imp_`. Both names refer to the same import address table slot.

MinGW AMD64 objects can also use their standard `.refptr` cells to
access imported data. The linker can bind a zero-addend pointer cell
from either an import library or a DLL. Other direct references to imported
data can use a MinGW v2 pseudo relocation table when linked startup code
supplies and calls `_pei386_runtime_relocator`. The runtime must apply the
table before accessing the pointers. A 32-bit relocation remains subject
to the address range of that operand after the DLL is loaded.

For MinGW startup code, the linker provides `__CTOR_LIST__` and
`__DTOR_LIST__` when requested, including the sentinels and ordered
contributions from the corresponding sections. Definitions supplied by
the link inputs take precedence.

Windows executables can export functions and data for DLL plugins. Declare
them with `EXPORT` directives, a `NAME` module definition with `EXPORTS`, or
`/EXPORT:` in the project's link flags. Add `/IMPLIB:path.lib` to an
executable target's link flags to publish its import library alongside the
image. Quote the complete flag when the path contains spaces. Standalone
links use `mld --pe --implib path.lib`.

COFF `MANIFESTDEPENDENCY` directives embed side-by-side assembly dependencies
in a manifest resource. Executables use resource ID 1 and DLLs use ID 2.
Repeated identities are emitted once. A supplied manifest for the same
resource ID conflicts with generation.

To select a custom Win64 entry point in a Meh target, use
`LinkFlags("release", "/ENTRY:entry_symbol")`. The selected entry point
is responsible for any startup required by its code. A DLL entry point
uses the Win32 `DllMain` signature.

Use `/RELEASE` in the Windows target's `LinkFlags` or a COFF directive
to write a PE image checksum. Standalone links can use `mld --pe --checksum`.

Set the executable's default stack reservation and optional commit size with
`/STACK:reserve[,commit]` in project `LinkFlags` or a COFF directive.
Standalone links can use `mld --pe --stack reserve[,commit]`. COFF settings
override the requested values and `STACKSIZE` in a module-definition file
takes precedence for each value it supplies.

For a DLL with an export list in a module-definition file, use
`mld --pe --dll --def exports.def` or include the `.def` path in the Meh
shared library's `LinkFlags`. The file supports an optional `LIBRARY`
name for the import library and `EXPORTS` entries with aliases, ordinals,
forwarders, `NONAME`, `DATA` and `PRIVATE`. Use `BASE=address` on
`LIBRARY` for a DLL or `NAME` for an executable to set the preferred load
address. Both kinds of image can declare `VERSION`, `STACKSIZE` and
`HEAPSIZE` in the definition file.

A GNU-style entry `public[=symbol] == lookup` exports `public` from the DLL
and records `lookup` as the import library's lookup name. `NONAME` entries
are imported by ordinal.

Use `local[=symbol] EXPORTAS public` to publish `public` in the DLL and keep
`local` as the symbol used by clients of the import library.

A `CONSTANT` export adds `symbol` and `__imp_symbol` to the import library
as two names for the same import address table slot. `DATA` exposes only
`__imp_symbol`.

An export alias can name an imported function, including a delay-loaded
function. The exported address points to the local import thunk. A DATA
alias can explicitly name an `__imp_` symbol to export its local import
address-table slot.

To opt a Windows AMD64 DLL into MinGW automatic exports, use
`mld --pe --dll --export-all-symbols` or set
`dll.LinkFlags("release", "vendor.obj --export-all-symbols")` in the project.
The linker adds eligible public native symbols from loaded objects and
archives, honours visibility directives, and preserves explicit exports.
Compiler-generated Meh code and Win64 bridges publish their explicit
contract exports.

To embed Windows resources in an executable or DLL, pass one or more
compiled `.res` files to `mld --pe` or list them in the Meh target's
`LinkFlags`. Resources with distinct type, name and language combinations
are merged. With `cvtres` or `llvm-cvtres`, supply a single preconverted
resource object as the resource input. Use `mld --pe --dll` with only
resource inputs for a resource-only DLL.

For declarative Windows DLL targets, `mehc package` and `mehc install`
put the DLL and its import library together in `bin` and put the
generated C header in `lib`. A Meh client can use `@dynlib` with the
installed DLL path. A C client can use `lib` as an include directory
and link against the import library in `bin`. Custom binary and library
installation directories apply to these files.

The build cache can restore Windows executables, static libraries and DLLs
from their Meh sources and captured linker inputs. DLL entries include the
import library and generated header. Before restoring an entry, the compiler
checks that implicit SDK libraries still resolve to the same paths and
contents. With ordinary Clang C or C++ builds, the compiler preprocesses
each source before checking the cache. This accounts for the current
header search results, SDK headers and expanded macros. A cache hit
skips native code generation and linking. Compiler wrappers and Clang
configurations that change the driver recipe use the ordinary build path.
The compiler also uses that path if Clang rejects its preprocessed input.

From a checkout with an existing `mehc`, build the Windows AMD64
distribution with the following command.

```sh
mehc package . --target windows/amd64 --format zip --shared-runtime external --stdlib ./stdlib
```

Extract the archive and keep its `bin` and `stdlib` directories together.
The shared providers and their import libraries live beside `mehc.exe` in
`bin`. The release script also writes `dist/libraries/meh-runtime-<version>-windows-x86_64.zip`
for applications that only need the shared providers. Put the DLLs next to
the application executable or on `PATH`.

To build a standalone Windows AMD64 compiler executable, run the following
command from the repository root.

```sh
mehc build mehc --target windows/amd64 --runtime full --static-runtime --static-stdlib --stdlib ./stdlib -o mehc.exe
```

The compiler executable contains the runtime and library code it uses.
Compiling other programmes also requires the standard-library source tree.
For automatic discovery, put `mehc.exe` in `bin` and keep the matching
installed `stdlib` directory beside `bin`. The installed tree includes
`manifest.json` in each module. When using the sources from a Git checkout,
point `--stdlib` at that checkout's `stdlib` directory.

```powershell
& 'C:\Tools\mehc.exe' build .\main.meh --stdlib 'C:\Source\meh\stdlib'
```

From the repository root, run the Windows-host smoke test with an existing
compiler and a runner. Use `env` from a Windows POSIX shell, or pass a launcher
that preserves the working directory, arguments, environment and exit status.
The optional standard-library argument uses the path visible to Windows.

```sh
sh tests/toolchain/windows_host_smoke_test.sh env /c/Tools/mehc.exe 'C:/Source/meh/stdlib'
```

The test runs a project in a directory with spaces and non-ASCII characters,
restores its executable from the build cache and checks that a failed link
preserves the executable.

When building macOS output from Windows, give the built-in Mach-O linker a
locally staged SDK via `--sysroot` or an absolute `SDKROOT` path. If the
inputs need compiler-rt builtins, point `MEH_DARWIN_BUILTINS` to a matching
`libclang_rt.osx.a`. The compiler can find installed Linux musl and FreeBSD
sysroots in the standard toolchain plugin cache. An explicit `--sysroot`
takes precedence.

On Windows AMD64, `os.SpawnConfiguredGroup` can map files and pipes to
child descriptor numbers beyond the three standard streams. Open descriptors
marked inheritable keep their numbers unless the spawn configuration maps or
closes them. An explicit mapping can use a close-on-exec source. The startup
descriptor block supports slots 0 through 7280, with the receiving C runtime
free to enforce a smaller descriptor table.

On Windows, socket descriptors support `os.Dup`, `os.DupTo` and
`os.SetNonBlocking`. Aliases share the socket's blocking mode and can be
closed independently. Newly accepted connections start in blocking mode.
Socket aliases stay in the parent process. Explicit child mappings of
socket descriptors return an error.

The Windows `filewatcher` backend watches files and immediate directory
children. `Watcher.Next` supports nonblocking polls and millisecond timeouts.
An `Overflow` event requests a rescan when the notification stream loses
changes.

On Windows, `SpawnConfiguredGroup` with group zero creates a console process
group. `ProcessGroup` reports the group for leaders created by the runtime
until they are reaped. `SignalGroup` delivers `SIGBREAK` to members sharing
the caller's console. For groups it creates, Meh uses a Windows job object.
`SignalGroup` with `SIGTERM` or `SIGKILL` terminates the job and its
descendants, including after the leader is reaped. Signal zero probes
whether the job still contains live processes. Windows assigns console
group membership at creation.

On Windows, `process.Command.setSession()` starts a child detached from the
parent's console in its own supervised job. Files and pipes can be inherited
or mapped explicitly. Implicit console descriptors are omitted, and explicit
console mappings return an error. `os.Session` reports the Windows Terminal
Services session ID, which a detached launch shares with its parent.

An optional PowerShell bootstrap script takes a Windows AMD64 `mehc.exe`
with embedded runtime and standard-library support:

```powershell
.\scripts\bootstrap.ps1 -Stage1 'C:\Tools\mehc.exe' -Output 'C:\Build output\mehc.exe'
```

The script builds the checkout's `mehc/mehkfile` against its own `stdlib` and
uses the seed's host target.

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
Musl cross-builds discover the installed sysroot. Native musl builds use it
when the system is missing startup objects. Use `--sysroot` to select a
different one. FreeBSD plugins are `toolchain.freebsd-arm64` and
`toolchain.freebsd-amd64`.

For hosted Linux musl builds with the in-process linker, use
`--pack-relative-relocs` to reduce the relocation tables in executables and
newly built shared libraries. Run those images with musl 1.2.4 or later.
Ordinary builds use RELA for compatibility with older loaders.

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

The native amd64 backend accepts `none/amd64` ELF builds with user-owned
`_start` assembly and a linker script. Its scalar `--runtime minimal` path emits a native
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
