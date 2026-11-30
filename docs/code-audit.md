# Compiler, runtime, standard library and tools audit

## Toolchain audit at `b2a70abf`

Audited compiler revision `b2a70abf8f8003439cd3b4751d69e1d86a8b0d76` and
benchmark checkout `4f2f006`. The language specification and supported
platforms are held fixed. The recommendations below are for review.

The installed `d64e7245` compiler built a fresh Darwin ARM64
`v0.81.3-b2a70abf-20261130` compiler from the audited tree with a new cache.
The fresh image links only system libraries. Tool and application builds
used the audited standard-library sources and, where requested, embedded
matching providers. The separate archive-install walkthrough used a local
older distribution and its own bundled providers. Commands, terminal streams,
statuses, fixtures and platform header dumps are under
`/tmp/meh-build/audit`.

### Prioritised findings

| Priority and finding | Impact and evidence | Confidence and smallest remedy |
| --- | --- | --- |
| P1. `run` overwrites unrelated explicit and default outputs | `build cpu.meh -o sentinel` exited 1 and preserved a foreign file. `run cpu.meh -o sentinel` replaced it and returned the new application's exit 23. In a separate scratch directory, `run plain/main.meh` replaced a foreign `build/run/main` and returned 41. The default path depends on the source basename, so distinct files can also collide. | Reproduced on Darwin ARM64. Use normal output ownership and `--force` for explicit destinations. Allocate a private run path or verify ownership for every implicit destination. [Run build options](../mehc/build/driver/build_commands.meh#L7) · [Default output](../mehc/build/driver/build_commands.meh#L313) |
| P1. Directory `build -o` can bypass the single-file overwrite guard | `build plain -o plain-output`, where `plain` is a source directory with one file and no plan, replaced a foreign file and returned 0. Single-file and declarative-project controls rejected a foreign output and preserved it. The core owner check excludes project and source-directory builds. | Reproduced on Darwin ARM64 with a runtime-free image. Make an explicit destination carry the same ownership requirement regardless of source selection. Test declared default outputs separately. [Output-owner selection](../mehc/build/driver/build_core.meh#L278) |
| P1. `clean` treats an inferred or declared path as proof of ownership | A fresh scaffold had never been built. Placing an unrelated file at its planned executable path and running `clean` removed the file, exit 0. A plain source directory behaved the same way for its inferred output. The declarative implementation also recursively removes declared directories and unlinks fixed provider names. | File deletion reproduced in both modes. Directory and provider handling verified in source. Verify recorded digests under the output lock before deletion. Use a preview and explicit opt-in for untracked legacy outputs or whole directories. [Clean implementation](../mehc/build/driver/build_commands.meh#L193) · [Recorded ownership](../mehc/build/publication/build_output_publication.meh#L68) |
| P1. `package -o` overwrites an unrelated archive without `--force` | Placing plain text at the requested archive path and invoking `package --format tgz -o archive.tgz` replaced the file with gzip data, exit 0. Staging prevents a short archive from appearing at the public path, but publication renames over the destination without verifying ownership. | Reproduced on Darwin ARM64. Preflight and revalidate the destination under an output lock. Use no-replace publication for a new path and an ownership record for subsequent refreshes. [Package publication](../mehc/build/publication/build_package.meh#L328) |
| P1. `script-lib -o` can overwrite an unrelated companion header | With a minimal synthetic source checkout, building to a new archive path replaced an unrelated sibling `mehscript.h` and returned 0 without `--force`. A failure writing that header also occurs after the archive build. | Reproduced on Darwin ARM64 through the actual command. Apply the existing build artifact-set publisher to the archive and header together, with a documented output name. [Script library publication](../mehc/tooling/commands/script_library.meh#L59) |
| P1. `emit-ir -o` writes through output symlinks | A dangling destination symlink caused freestanding WASM32 IR to create the symlink target, exit 0, without `--force`. With `--force`, a live symlink caused a different existing file to be overwritten. | Both reproduced in scratch directories. Inspect the destination entry itself, reject symlink destinations and stage the IR before no-replace or authorised replacement. [IR writer](../mehc/check.meh#L436) |
| P2. A record error follows successful artifact publication | `build --record absent-parent/record.json -o record-artifact` returned 1 after publishing an image that executed with exit 23. CI sees a failed job with a new executable at the requested path. Coverage finalises its report after running the harness. | Build failure and surviving image reproduced. Coverage ordering verified in source. Validate or reserve destinations before work and define failure and recovery for each requested output. [Build handler](../mehc/cli.meh#L161) · [Record publication](../mehc/build/driver/build_decisions.meh#L11) · [Coverage finalisation](../mehc/tooling/commands/harness_coverage.meh#L53) |
| P2. `run` loses the argument boundary on projects | `run hello -- --user-arg` built the project and then exited 1 with “no binary named '--user-arg'”. The first remainder token is interpreted as a target on a project and as an application argument on a source file. The target check occurs after compilation. | Reproduced on Darwin ARM64. Preserve the separator in parsing, require explicit target selection in the canonical form, and resolve it before the build. [Run operands and target resolution](../mehc/build/driver/build_commands.meh#L22) |
| P2. `emit-ir` advertises options it cannot honour | Default invocation fails on Darwin with a WASI-only error. Hosted WASM32 IR for a scalar `main` and a hello-world source failed with “missing resolved global 'chanStatsEnabled'”. The freestanding library case emitted identical IR when `--emit-asm` was supplied and produced no assembly. It also exited 0 with an overwrite warning when emission was blocked by an existing file. | Reproduced on Darwin ARM64. Restore the hosted scalar IR probe, give IR its own flag set and WASI default, and distinguish a successful emission from a blocked write. [Registration](../mehc/cli.meh#L140) · [IR output](../mehc/check.meh#L317) |
| P2. `--emit-asm` understates support and says little about the artifact | Help says “Retain Darwin/ARM64 assembly as <output>.s”. Darwin AMD64 and hosted Linux ARM64 and AMD64 also produced sidecars. Freestanding ARM64 ELF and Windows AMD64 rejected the option. This affects help and Bash/Zsh completion wherever build flags are shared. | Reproduced for all listed probes. Describe the sidecar and its actual support, then derive help and capability checks from the same predicate. [Build gate](../mehc/build/driver/build_core.meh#L324) · [AMD64 rendering](../mehc/amd64/object/amd64_leaf_output.meh#L609) · [ARM64 freestanding gate](../mehc/arm64/object/arm64_freestanding.meh#L61) · [Windows gate](../mehc/platform/link/windows_amd64_target.meh#L173) |
| P2. Diagnostics and plans cannot reconstruct a build invocation | From a scratch directory with the standalone compiler, `doctor` and declarative `clean` cannot locate the standard library. Build succeeds with `--stdlib`, which both commands reject. `plan` accepts many build policy flags but rejects `--freestanding`. Doctor also calls Darwin AMD64 “not runnable” on the tested Apple silicon host, where Rosetta executes the target. | Reproduced for library discovery, plan parsing and the doctor message. Share resolution operands and report checked, linked and executed states separately. A clean command can use recorded outputs for completed builds. [CLI registration](../mehc/cli.meh#L387) · [Plan flags](../mehc/cli.meh#L560) · [Doctor probe](../mehc/build/driver/build_commands.meh#L646) |
| P2. `mld` mode changes with the position of an option | Default help describes POOKA, PE requires a leading `--pe`, and an `-arch` token sends argv to the Darwin linker, which rejects `--help`. The dispatch scan understands a short list of operand-taking options and stops at `--`. A user has to know the dialect before discovering its options. | Confirmed by source and help probes. Expose explicit dialect subcommands and keep a compatibility entry point for native linker argv. [Mode dispatch](../tools/mld/main.meh) · [Darwin parser](../stdlib/macholink/darwin_command.meh#L54) |
| P2. `mld -o` has different overwrite rules by dialect | The Darwin mode replaced an unrelated sentinel with an executable, exit 0. PE and POOKA use a shared no-replace publisher. The historical Darwin mode-permissions repair protects readiness and still permits replacement. | Darwin reproduced with an independent C object and an image returning 17. PE and POOKA verified in source. Keep Apple driver compatibility for legacy argv. Give the new explicit human-facing modes a documented and consistent replacement policy. [Darwin publication](../tools/mld/darwin_output.meh) · [POOKA and PE publication](../tools/mld/pooka.meh#L65) |
| P2. `dist` switches between two release contexts based on the directory | Presence of `meh.mod` switches to module archives. Otherwise, compiler distribution is available only without a directory operand and delegates to checkout scripts near the executable. `dist hello --list` on a newly scaffolded plain project failed with “module distribution requires meh.mod”. Its help also includes an option for uploading signed artifacts. | Reproduced for the module branch. Give module distribution its own command. Route compiler archives, package verification and publication through explicit checkout entry points. Keep old invocations as adapters. [Dispatch](../mehc/cli.meh#L243) · [Checkout delegation](../mehc/build/driver/build_commands.meh#L80) |
| P2. Plugin replacement has a gap between directory renames | Reinstallation moves the current payload aside before moving the replacement into place. A reader can observe a missing sysroot during that gap, and a concurrent installer or interruption can complicate restoration. This affects `tool install --reinstall`, plugin resolution and builds consuming its paths. | Source review. Serialize install, remove and clear per component, and design immutable payload selection with a single commit point and an interruption test. [Plugin publication](../mehc/tooling/toolchain/tool_install.meh#L121) |
| P3. Root grouping has three commands in its catch-all | `shape`, `update` and `tidy` appear under “Other commands” despite fitting formatting or dependency work. Help group tests assert the named headings but leave the catch-all unchecked. | Reproduced in fresh help and covered by source review. Place each public command exactly once and have the help test assert complete membership. [Groups](../mehc/cli.meh#L492) · [Help regression](../tests/toolchain/help_groups_test.sh) |
| P3. API documentation silently changes when `--format` is supplied | `docs --target darwin/arm64 --stdlib missing hello` returned `[]` and exit 0, while adding `--format markdown` made it resolve the library and fail. Plain `docs` uses the legacy export inventory, semantic `docs --format json` emits a different structure, and `mehdoc` calls semantic docs with Markdown by default. | Reproduced on Darwin ARM64. Give the legacy inventory a name, retain its JSON shape, and reject unsupported operands there. [Compiler docs handler](../mehc/cli.meh#L86) · [Documenter](../tools/mehdoc/main.meh#L27) |
| P3. Module-only initialisation quietly drops a template | `init --template web example.com/a/b` exited 0 and created only `meh.mod`. The positional is treated as a module identity in this form, although the same help also describes it as a directory. | Reproduced in a scratch project. Expose module initialisation explicitly and reject a scaffold template in that mode. [Initialisation](../mehc/tooling/commands/scaffold.meh#L419) |
| P3. The meaning of `install -o` depends on whether the path exists | Shared help describes an output destination. An existing path switches installation to prebuilt-artifact input and skips compilation. An unrelated text file was rejected by target format validation, with an error about a build artifact. This is observable even with an explicit prefix. | Reproduced on Darwin ARM64. Expose prebuilt installation as `--from-artifact` and keep the old form as an adapter with a precise diagnostic. [Install input selection](../mehc/build/publication/build_install.meh#L96) |

### Command surface and implementation paths

| Surface | Public entry points and where their grammar comes from |
| --- | --- |
| Compiler | `new`, `init`, `check`, `shape`, `modules`, `plan`, `dump-ast` (`dump`), `emit-ir` (`ir`), `docs`, `lib abi`, `build`, `run`, `testify`, `test`, `bench [compare]`, `install`, `package`, `dist`, `update`, `tidy`, `clean`, `cache [clear\|modules [clear]\|plugins [clear]]`, `doctor`, `tool [list\|install\|remove\|status]`, `script`, `script-lib`, `version` (`ver`, `-v`, `--version`), `help`, `completion bash\|zsh`. Build, install, package, run, test, bench, script-lib and emit-ir inherit the build flag table. Plan has a handwritten subset. [Registrations, aliases and option defaults](../mehc/cli.meh) · [Argument dispatch](../stdlib/args/command.meh) |
| Shipped tools | `mld` has POOKA, Darwin and PE grammars. `mob` inspects files and has `roundtrip`. `mehdep` reads build decisions and emits JSON, DOT or SVG. `mehdoc` wraps semantic compiler docs. `mehprof` renders a runtime capture as JSON. `mehloc` counts a source tree with optional `--by-file`. `mehlange` is a framed stdio process with no argument parser. `meh-tools` provides `generate-intrinsics (gi)`, `generate-runtime-types (grt)`, `generate-targets (gt)`, `generate-toolchain-catalog (gtc)` and `audit-runtime-symbols (ars)`. Darwin compiler packages also provide `meh-uninstall`. [Tool build manifest](../mehkfile) · [Maintenance dispatch](../tools/meh-tools/meh-tools.meh) · [Installer removal](../scripts/uninstall-meh.sh) |
| Repository entry points | `./package` builds compiler, library and bootstrap archives, `./release VERSION` coordinates paired release tags, signed installers and publication, and `./publish [--check] VERSION` validates or uploads. Supporting entry points include shell and PowerShell bootstrap, `dist-{tarball,pkg,signed-darwin}.sh`, native `installer/package.sh build\|check`, `check-dist-archives.sh`, `release-acceptance.sh`, `release-tool`, runtime installers, object fingerprinting and WASM building, profiling reports and test wrappers. Some executable scripts are installer hooks or sourced library code. [Package](../package) · [Release](../release) · [Publish](../publish) · [Scripts](../scripts/) |
| Benchmarks | Compiler harness controls include `--run`, `--count`, `--timeout`, `--observations` and `bench compare`. The sibling benchmark checkout adds compiler/size/check/IR, self-host comparison, coroutine and workload scripts, with separate direct and LLVM acceptance lists. Repository static build timing uses a pinned compiler and revision with medians and image checks. [Harness flags](../mehc/cli.meh#L674) · [Benchmark checkout](../../meh-bench/README.md) · [Timing gate](../scripts/check-static-build-time.sh) |

The scratch inventory stores raw help and stream sizes by invocation in
`inventory/status.tsv`. It also stores the compiler and tools' argument
registration sites, manual option spellings, tracked scripts, and environment
key occurrences in `inventory/{grammar.txt,manual-options.tsv,scripts.tsv,env-sites.tsv,script-env-sites.tsv,bench-files.tsv,bench-sites.tsv}`.
The source indexes include helper and compatibility spellings. A spelling in
an index alone establishes no supported invocation. Environment inventory
uses names and source sites.

Fresh `mehc` with no arguments printed root help to stdout and returned 0.
An unknown command returned 1 on stderr. `meh-tools --help` and
`meh-uninstall --help` printed usage on stderr and returned 2. Redirecting
stdin from EOF, `mehlange --help` returned 1 without output. Its public
automation surface is the framed protocol rather than the command grammar.

Resolution ties the command families together.

- **Sources and modules.** A directory can be a declarative plan, an inferred
  binary or a source-only module depending on the command and manifest.
  Target choice flows into grouped source discovery and analyzer import
  selection. Locked and offline builds read verified dependency content,
  while module maintenance stages both manifest and lock outputs. Treat the
  source/plan boundary and resolver diagnostics as one flow in changes to
  `check`, `modules`, editor integrations and `build`.
  [Source selection](../mehc/build/driver/build_spec.meh) ·
  [Analyzer loading](../mehc/compiler/b_analyzer_loader.meh) ·
  [Module publication](../mehc/build/modules/module_publication.meh)
- **Target and tool precedence.** Compiler aliases normalise to target
  triples, while a native ELF host can infer its libc from the interpreter.
  The declarative plan wins for declared settings unless `--override`
  accompanies an explicit flag. The selected `--profile` controls
  declarative flags. Explicit `--cc`, `--cxx` and `--sysroot` lead
  environment and discovery for their respective tools. `SDKROOT`,
  `DEVELOPER_DIR`, `TOOLCHAINS`, `MEH_LLVM_PREFIX`, plugin roots and PATH
  contribute at different resolution stages. The standard library uses
  explicit `--stdlib` first, then its cache root, executable-relative,
  system and working-directory candidates in order.
  [Declaration merge](../mehc/build/driver/build_mehk_options.meh#L85) ·
  [Library search](../mehc/build/driver/build_tools.meh#L725) ·
  [Toolchain prerequisites](installation.md)
- **Runtime, ABI and native linking.** `--runtime` chooses runtime
  capabilities. `--shared-runtime`, `--static-runtime`, `--static-stdlib`,
  `--static-native` and `--static` combine provider placement and native
  linking. Provider diagnostics, ABI and target flavour affect the link
  and cache inputs. Preserve calling-convention fixtures, paired providers
  and ownership tests when moving decisions into a common resolver.
  [Provider selection](../mehc/build/driver/runtime_providers.meh) ·
  [ABI constants](../mehc/compiler/abi.meh) ·
  [Publication from captured bytes](../mehc/build/cache/build_cache_outputs.meh)
- **Reports, caching and recovery.** The build flag `--profile` selects the
  plan's compile/link settings. `--profile-functions` instruments calls and
  `--profile-symbols` preserves symbols. Runtime capture paths
  (`MEH_PROFILE_OUTPUT`, `MEH_MEMORY_TRACE_OUTPUT`,
  `MEH_CORO_TRACE_OUTPUT`) are consumed at execution. Build cache keys
  capture outputs, source and tool/provider inputs, while an explicit
  `--cache-compiler-epoch` allows reuse across compatible compilers.
  Build publication uses ownership records and guards around staged
  artifact sets. Audit auxiliary files and clean operations against the
  same ownership boundary.
  [Runtime profiling](runtime-profiling.md) ·
  [Cache inputs](../mehc/build/cache/build_cache_inputs.meh) ·
  [Cache record](../mehc/build/cache/build_cache_record.meh) ·
  [Output ownership](../mehc/build/publication/build_output_publication.meh)
- **Objects and distribution.** `mob` delegates classification and decoding
  to the object libraries. PE and POOKA linkers stage requested outputs with
  no-replace publication. Darwin stages permissions before moving the
  executable. Release assembly has a separate transport path that checks
  tags, assets and final hashes before publishing. ABI and archive checks
  must identify the target alongside the provider and executable.
  [Inspector](../tools/mob/main.meh) · [POOKA publication](../tools/mld/pooka.meh#L65) ·
  [Darwin publication](../tools/mld/darwin_output.meh) ·
  [Release acceptance](../scripts/release-acceptance.sh)

### Proposed CLI contract

Keep the common verbs `new`, `check`, `build`, `run`, `test` and
`bench` at the root. Group help by project setup, source inspection, build
and test, module management, packaging, environment maintenance and scripting.
Keep standalone tools as small entry points. Generate their options, aliases,
help and completions from the same argument declarations where applicable.

| Task | Current invocation | Proposed canonical invocation |
| --- | --- | --- |
| Run the default or a named program | `mehc run . app arg` | `mehc run . --binary app -- arg`. Omit `--binary` for the default runnable binary. `--` always starts child argv. |
| Inspect a freestanding build | `mehc build --freestanding -T none/arm64 .` | `mehc plan --freestanding --target none/arm64 .`, followed by the same options on `build`. `check` can use the same target when checking those sources. |
| Produce native assembly or WASI IR | `mehc build --emit-asm -T darwin/arm64 app.meh`, `mehc emit-ir -T wasi/wasm32 app.meh` | Keep both verbs and flags. `emit-ir app.meh` defaults to `wasi/wasm32`. Help lists only IR options, and `build --emit-asm` documents the sidecar and supported native backends. |
| Override runtime and native link policy | `mehc build --override --runtime full --static-runtime --static-stdlib .` | `mehc build --override --runtime full --runtime-link embedded --stdlib-link embedded .`. Use `--system-link static` only where target policy allows. |
| Choose the kind of output format | `mehc build --freestanding --format raw .`, `mehc package --format tgz .` | `mehc build --freestanding --image-format raw .`, `mehc package --archive-format tgz .`. |
| Install a prebuilt artifact | `mehc install -o app --prefix DEST .` with an existing `app` | `mehc install --from-artifact app --prefix DEST .`. |
| Inspect or publish a module | `mehc modules --packages --json`, `mehc dist . --list`, `mehc tidy` | `mehc module list --json`, `mehc module dist --list .`, `mehc module tidy`. Add `module init` and `module update`. Keep `modules` for the resolved source inventory. |
| Write API docs | `mehc docs --format json .`, `mehdoc --format html .` | `mehc docs --format json .` for semantic output, `mehc docs exports FILE` for the legacy inventory. Keep `mehdoc` as a Markdown-default wrapper. |
| Use the standalone linker | `mld --pe -o app.exe app.obj`, `mld -arch arm64 -o app app.o`, `mld -o kernel.elf --format elf unit.pooka` | `mld pe -o app.exe app.obj`, `mld macho -arch arm64 -o app app.o`, `mld pooka -o kernel.elf --format elf unit.pooka`. Each mode has executable help. |
| Prepare archives or release | `mehc dist --format tar.gz`, `./package`, `./publish --check VERSION` | Use `./package` for compiler artifacts, `./publish --check VERSION` to validate them, and `./release VERSION` to coordinate a release. Advertise the checkout requirement. |

- **Options and precedence.** `--target` is one normalised target except
  for commands explicitly supporting multiple artifacts. Report supported
  target aliases, including `-T`, and reject incompatible execution
  targets before building. Resolve effective policy as defaults, discovery
  and environment, then project/target declarations where applicable. Apply
  explicit flags for undeclared settings and let `--override` replace
  declarations with explicitly provided values. Command controls such as
  `--output`, `--force` and the child argv apply at invocation level.
  Preserve `--static` as a compatibility preset, with per-target support
  displayed by `plan`. Validate contradictory explicit policies with the
  value and its source in the diagnostic.
- **Artifacts and reports.** `--runtime` chooses capabilities,
  `--runtime-link` and `--stdlib-link` choose providers, and
  `--system-link` chooses the system link policy. `--profile` remains
  the build-plan profile. Keep explicit instrumentation, symbol retention,
  record and coverage controls. `--offline` continues to imply
  `--locked`. Show cache root and mode, effective policy, provider inputs
  and final output paths in the resolved plan. Include an optional origin
  for each policy value.
- **Streams and exit codes.** Help, version, completion, requested machine
  output and program stdout use stdout. Diagnostics and progress use
  stderr. `--quiet` suppresses progress, and child streams and statuses
  pass through `run`. Version machine interfaces and retain their current
  formats, including `mehc-plan/v1`, `mehc-modules/v1` and
  `mehprof/v1`. For new entry points use 0 for help/success, 2 for usage
  errors and 1 for tool/operation failures. Preserve the legacy exit map
  and child exit status while adapters are supported. If a requested report
  fails after a build or test, state which outputs were committed.
- **Output ownership.** A destination path names the intended file.
  Create it exclusively, refresh a recognised output, or require
  explicit replacement permission. Apply the same checks to archives,
  companion headers, assembly, dSYMs and requested reports. Reject
  symlink leaves and unsafe parent traversal. Stage and validate the
  whole set before publication, recheck the destinations under the
  publication guard, and preserve the previous generation on failure
  where the operation promises a set of outputs. Reserve a separate
  copy/install operation for an explicitly selected input artifact.
  For `clean`, use the recorded artifact set and offer a read-only
  preview before permitting removal of untracked legacy files.
- **Compatibility.** Generate completions for both spellings. Preserve
  `ver`, `ir`, `dump`, `--kernel` and established short flags. Add
  new names without shifting the semantics of existing format or static
  flags. Keep implicit positional run selection for legacy argv without
  `--binary` or a separator during migration. Preserve native `mld`
  driver syntax, leading `--pe` and default POOKA invocations. Preserve
  the bare `mehc docs` JSON contract until consumers move to the explicit
  export-inventory form. Any later deprecation notice goes to stderr.
  The output-ownership fix for explicit `run -o` takes precedence over
  compatibility with an implicit overwrite.

### Roadmap and acceptance

| Phase | Changes, affected callers and acceptance |
| --- | --- |
| 1. Bounded fixes | Apply the build artifact guard to every source-selection mode and reuse it for `run`, `clean`, `package`, `script-lib` and IR. Validate named run targets and record destinations before compilation. Correct `--emit-asm` and help grouping, and make doctor describe its actual execution coverage. Update getting-started and installation docs plus `help_groups_test.sh` and `shell_completion_test.sh`. Accept when a missing target produces no build, every root command has exactly one group, and help agrees with the backend probes. |
| 2. Shared argument and resolution infrastructure | Add an operand-boundary model to `stdlib/args`, reuse option definitions between command families, and expose effective policy with origins. Give IR, check, clean, plan and doctor their applicable subsets. Validate before effects. Exercise CLI vs plan vs environment precedence, target aliases and comma-separated operands, cache hits and invalidation, usage status and streams, and Bash/Zsh completion of old and new forms. Keep existing AST and JSON consumers working. Depends on locking down streams and the observed old invocations, including VS Code's command wrapper and LSP framing. |
| 3. Migrations and publication | Add module and linker subcommands, canonical policy and format names, and guarded plugin publication. Update README and installation examples, native driver invocations, benchmark scripts and package/release entry points before considering deprecation. Validate byte-equivalent healthy linker outputs, failure atomicity for artifact and report sets, interrupted plugin update and concurrent lookup, paired release retry, and host-specific installer validation. Depends on the common grammar and resolution contracts in phase 2. |

Use a shared publication test matrix for phase 1. Exercise an absent
destination, an owned output, an unrelated file, a foreign file replacing a
previously owned output, live and dangling symlinks, and a directory at a
companion path. Check exit status, streams and preserved bytes in each
case. Run cold, cached and concurrent cases. Inject a failure after staging
one companion and assert the complete previous generation survives. Also
check that explicit replacement changes only the selected regular files
and that `clean` preserves a user file in every declared output directory.
Repair the stale owned-output fixture or replace it with process-level
checks using the real publisher. [Existing build controls](../tests/toolchain/backend_selection_test.sh) ·
[Owned-output fixture](../tests/toolchain/cache_owned_outputs_test.sh)

### Verification and remaining evidence

| Workflow or target | Audit coverage |
| --- | --- |
| Setup, shell and editor | Extracted the available older Darwin ARM64 archive into an isolated prefix. Its `doctor`, default shared-provider build, executable and `mehdoc` worked with a scratch home and cache. Fresh grouped-help, interactive Bash and Zsh completion, VS Code helper and framed language-server tests passed. The language-server fixture passed from the repository root, where it resolves its standard-library path. |
| Project development | With the audited compiler, exercised templates, `new`, `init`, `plan --json`, `check`, lint, native build and cache reuse, run, tests, repeated benchmark comparison, both documentation modes, module inventory, clean, installation to a scratch prefix and explicit-path project packaging. The docs wrapper and declarative clean were also rerun with appropriate library discovery. The relative-module and module-publication fixtures passed. Live dependency updates and plugin downloads were outside the execution sample. |
| Debugging, profiling and objects | Built a symbolised ARM64 image and dSYM, captured instrumented calls, rendered `mehprof/v1`, opened the build record with `mehdep`, inspected Mach-O and DWARF with `mob`, and resolved a symbol with LLDB. Batch launch failed on this host, so stepping and breakpoints at runtime remain unverified. The existing DWARF integration failed before its checks because its Go helper could not resolve Go standard-library packages. |
| Darwin ARM64 and AMD64 | Executed fresh ARM64 programs and fresh AMD64 programs under Rosetta. Both emitted assembly sidecars and passed ad-hoc signature verification. The AMD64 shared-library handle fixture used matching providers, ran under Rosetta and reported five releases with zero leaks. The ARM64 float-key fixture passed. The full AMD64 compiler and release installers were outside this execution sample. |
| Linux GNU and musl, FreeBSD | Built and inspected dynamic ELF images for ARM64 and AMD64. Header checks verified interpreter paths for each ABI. The ARM64 ELF assembly/link fixture also checked that an undefined-symbol failure preserved the previous image. These are static checks. QEMU was present, but no ready guest image or configured execution wrapper was available in the audit workspace. |
| NetBSD and OpenBSD | Compiler and runtime paths inspected. Fresh hosted builds for both architectures stopped at missing target libraries and requested `--sysroot`. Target sysroots and runnable guests remain evidence gaps. |
| Windows AMD64 | Built and inspected a PE32+ console image on Darwin. Windows execution, DLL loading, installer behaviour and Windows-specific paths remain unverified. |
| WASI and freestanding targets | Hosted WASI builds for both widths reported missing runtime operations. Hosted scalar IR failed on both widths. Freestanding WASM32 library IR lowered and linked with LLVM tools, and Node called its Wasm export and got 23. This exercised a module without host imports. Hosted WASI linking and execution, WASM64 execution and an Ennui boot remain unverified. |
| Release preparation | Reviewed tags, archive inventories, staging, permissions, signing, notarisation and upload code. The paired release fixture passed with disposable repositories and simulated GitHub, notarisation and installer trust, covering seven archive targets, both Darwin products, interruption and retry. Local ad-hoc signature checks on fresh native images passed. Developer ID signing, live notarisation, real publishing and the release-candidate self-host and pinned timing gates remain unverified. |

Previous relative-import and float-key fixes passed targeted reruns. The
module-publication fixture also passed staged failure tests. The isolated
owned-output cache test did not compile because its stub predates fields used
by the real output publisher. The ARM64 call-contract wrapper could not
resolve the compiler's internal modules in its extracted tree. Restore
coverage in those fixtures before using them as acceptance gates. The
historical contracts and source-only findings below retain their original
verification scope.

## Historical audit and follow-up

This audit covers revision `6aec78c1`. It focuses on source selection,
collection semantics, input handling and tool I/O. Relative import resolution
and Windows archive containment have the highest priority.

## High priority

### Relative imports can resolve to the wrong directory

The analyser deduplicates imports by their written name before resolving
relative paths against the importing directory. Two modules that each import
a sibling directory with the same name therefore share one import record.
A two-module check failed to resolve the second import and passed when that
directory was given a distinct name. Key relative imports by their resolved
identity and keep diagnostic sites tied to the importer.
[Import resolution](../mehc/compiler/b_analyzer_loader.meh#L594)

### Windows archive extraction can follow links outside the destination

The TAR extractor applies Unix path rules to symlink targets. Windows treats
backslashes as separators and accepts Windows absolute paths. The preflight
checks run before archive links exist, so they cannot establish containment
for later writes through those links. This finding follows from source review.
Validate paths and link targets with host path rules and enforce containment at
write time.
[Archive extraction](../stdlib/tar/extract.meh#L13)
[Windows path rules](../stdlib/os/path_windows_x86_64.meh#L8)
[Windows link creation](../stdlib/runtime/syscall_link_windows_x86_64.meh#L55)

## Medium priority

### Directory and import checks disagree on target variants

The directory selector treats WASM width suffixes as ordinary filenames.
On Darwin, two WASI-only variants of the same function produced a duplicate
declaration. A freestanding WASI inventory showed the same conflict. For
FreeBSD AMD64, a directory check selected the combined variant, but importing
that directory loaded both the OS-only and combined files because the import
loader computes a different base name. Share target ranking and basename rules
across project, import and editor discovery.
[Project source selection](../mehc/build/driver/build_spec.meh#L340)
[Import source selection](../mehc/compiler/b_analyzer_loader.meh#L47)

### Float keys disagree with scalar equality

The native runtime hashes and compares float keys by their raw bytes.
On Darwin ARM64, `0.0 == -0.0` evaluated to true, yet a map lookup and set
membership test using the opposite sign both missed. Inserting both signs
produced two entries in each collection. Define float key equality explicitly
and keep hashing and comparison consistent with it.
[Shared hash table](../stdlib/runtime/hash_table.meh#L8)

### A partial stdio frame delays earlier language server replies

The language server drains readable input before dispatching queued requests.
A read of the next frame can block even when the queue already contains a
complete request. With an ordinary notification split across two writes, the
initialisation reply arrived only after the second write. Dispatch complete
frames while retaining incomplete input for a later read.
[Inbox](../tools/mehlange/inbox.meh#L27)
[Frame reader](../tools/mehlange/protocol.meh#L12)

### JSON parsing has unbounded nesting and quadratic object insertion

The parser recurses into arrays and objects without a nesting limit. Each
object member also goes through `Set`, which scans all preceding keys for a
match. Valid objects with 1,000, 2,000 and 4,000 distinct keys took 16, 48 and
181 ms in one Darwin ARM64 run. The language server parses JSON before
validating the message. Bound nesting and use indexed insertion while
preserving object order and duplicate-key semantics.
[JSON parser](../stdlib/json/parse.meh#L52)
[Object insertion](../stdlib/json/json.meh#L144)
[Language server JSON input](../tools/mehlange/inbox.meh#L17)

### HTTP clients and reporting tools ignore short writes

Both HTTP/1 client paths make one write call and discard the byte count.
Plain TCP forwards the count from the operating system, so a successful short
write can leave the request incomplete while the client waits for a response.
The `mehdep`, `mehprof` and `mob` output paths also discard the returned
count. Reuse write loops that handle partial progress and fail on zero progress.
[HTTP streaming client](../stdlib/http/client.meh#L116)
[HTTP buffered client](../stdlib/http/client.meh#L184)
[TCP write](../stdlib/net/conn.meh#L53)
[mehdep output](../tools/mehdep/main.meh#L109)
[mehprof output](../tools/mehprof/main.meh#L65)
[mob output](../tools/mob/inspection.meh#L63)

## Lower priority

- **Grouped checks depend on path spelling.** Checking the same file through an
  equivalent relative path containing `..` lost its compiler module context.
  Resolve the source's identity before matching it to a group. Preserve
  filesystem resolution order across symlink components.
  [Group discovery](../mehc/check.meh#L30)
- **TAR extraction rejects a trailing separator.** The same regular archive
  extracted to a new absolute destination with no trailing slash. With a
  trailing slash, the ancestor loop passed the intended boundary and rejected
  an existing parent. Compare the destination and its ancestors using the same
  path representation. [Ancestor check](../stdlib/tar/extract.meh#L118)

## Fixes and collection equality

Relative imports use an importer-relative identity. Project builds, module
imports and the editor share target variant selection. Grouped checks resolve
equivalent path spellings. TAR extraction reserves a fresh directory and
populates directories and files before creating links. The JSON parser accepts
up to 256 nested containers and preserves member order when replacing a
duplicate key. The language server retains incomplete stdio frames between
reads. HTTP requests and tool output retry partial writes.

Map keys and set elements of type `float32` or `float64` use IEEE equality.
Either signed zero finds, replaces or removes an entry inserted with the
other sign. Each NaN insertion creates a distinct iterable entry. Lookup
and deletion by NaN miss, including when passed a key taken from iteration.
Dropping the collection releases these entries. Repeated insertions of the
same NaN bit pattern also share a hash, increasing probe lengths. The runtime
ABI changed to 7 to carry the float key comparison kind.

Records and tuples are currently unsupported as map keys. Ordinary record
equality compared floating-point fields according to IEEE equality in the
ARM64 probe. Both Darwin native backends compare whole maps by identity.
Aliases compare equal and separately allocated maps with identical entries
compare unequal.

## Review of the four audit fixes at `fdae512b`

The findings below describe revisions `2f2437d0` through `a105348d` and
their callers at the time of review. All ten findings have since been fixed.
The source links point to the repaired implementations.

### High priority

- **Coroutine scope records can be reclaimed twice.** On an ownerless scope,
  child completion drops the group lock before attempting reclamation. The
  final discovery guard also drops its reference, unlocks and then reads the
  child count. Either worker can return the record to its pool while the
  other still uses it. Give the final release to the worker that observes
  zero owners, children and guards under the group lock.
  [Child completion](../stdlib/runtime/coro_scope.meh#L375) ·
  [Guard release](../stdlib/runtime/coro_discovery.meh#L149)
- **OpenBSD AMD64 stack growth still uses two wrong offsets.** The signal
  installation writes flags at byte 24, leaving the actual flags at byte 12
  clear. The context setter writes the new stack limit to saved R12 at byte
  64. The runtime reads the limit from R15, saved at byte 88. Stack growth
  consequently lacks its requested alternate-stack delivery and restores
  the wrong register. Use offsets checked against the platform headers.
  [Signal installation](../stdlib/runtime/asm/context_openbsd_x86_64.s#L131) ·
  [Stack-limit setter](../stdlib/runtime/asm/context_openbsd_x86_64.s#L295) ·
  [OpenBSD signal action](https://raw.githubusercontent.com/openbsd/src/master/sys/sys/signal.h) ·
  [OpenBSD AMD64 signal context](https://raw.githubusercontent.com/openbsd/src/master/sys/arch/amd64/include/signal.h)
- **OpenBSD and NetBSD AMD64 condition waits can deadlock the scheduler.**
  Both implementations pass the condition address to the mutex unlock
  routine. This clears the condition counter and leaves the scheduler mutex
  held across the wait. Pass the saved mutex argument to the unlock routine.
  This bug predates the reviewed changes.
  [OpenBSD wait](../stdlib/runtime/asm/context_openbsd_x86_64.s#L236) ·
  [NetBSD wait](../stdlib/runtime/asm/context_netbsd_x86_64.s#L289)
- **TLS 1.3 servers ignore the client's declared signature scheme.** The
  initial and post-handshake client-authentication paths verify the signature
  using the certificate key alone. A trusted certificate and valid signature
  are still required, but the server can accept a scheme declaration that
  disagrees with the signature or its CertificateRequest. Check both the
  requested schemes and the declared scheme at each verification site.
  [Handshake](../stdlib/tls/live13_server.meh#L113) ·
  [Post-handshake authentication](../stdlib/tls/live13_auth.meh#L70) ·
  [RFC 8446 §4.4.3](https://datatracker.ietf.org/doc/html/rfc8446#section-4.4.3)
- **HTTP/2 DATA can exceed the peer's flow-control window.** The new writer
  splits bodies into frames, then sends every frame without tracking stream
  or connection credit. A request sent 65,536 DATA bytes on a connection
  with the default 65,535-byte windows and no updates. Both receive paths
  replenish only the connection.
  A compliant peer can reject an oversized transfer or wait indefinitely for
  stream credit. Track the two windows independently in each direction.
  [Writer](../stdlib/http/http2_flow.meh#L55) ·
  [Client receive](../stdlib/http/http2.meh#L351) ·
  [Server receive](../stdlib/http/http2.meh#L428) ·
  [RFC 9113 §6.9](https://httpwg.org/specs/rfc9113.html#WINDOW_UPDATE)

### Compiler and tool correctness

- **An unrelated module can break a direct compiler check.** The loader
  publishes a sibling's parse diagnostics before checking its module name.
  A direct check that passed at `6573f22a` now fails on a parse error in
  another explicitly named module in the same directory.
  Limit those diagnostics to the module being checked, preserving errors
  from genuine siblings. [Sibling loading](../mehc/compiler/b_analyzer_loader.meh#L96)
- **POOKA tools can overwrite a newly created output or publish a short
  object.** Both publishers check for existence and later rename over the
  destination. A concurrent creator can lose its output on POSIX. The
  round-trip command also ignores a successful short write. Use a
  no-replace operation to publish and check every byte before publication.
  [Round trip](../tools/mob/pooka.meh#L41) ·
  [Linker publication](../tools/mld/pooka.meh#L88)
- **The Darwin linker publishes an executable before setting its mode.**
  It renames the staged 0644 image over the destination, then calls
  `Chmod` by destination name. A concurrent launch can fail during that
  interval. A permission-setting error leaves the old executable replaced
  by an unusable image. Set the executable mode on the staged file before
  the rename.
  [Mode change and publication](../tools/mld/darwin_output.meh#L15)
- **The language server changes a Windows drive root into a relative path.**
  The URI decoder removes the leading slash, then normalises away the drive's
  trailing slash. Both `file:///C:/` and `file:///C:/a/..` decode to `C:`.
  Opening a drive root as a workspace can therefore resolve
  against that drive's current directory. Preserve the drive root separately
  from its path components. [URI decoder](../tools/mehlange/protocol.meh#L169)
- **The runtime symbol audit miscounts C++ definitions.** Its scanner expects
  an opening brace directly after the parameter list, missing a definition
  qualified with `noexcept`. It also counts definition-like text in string
  literals. The release check can consequently report a missing symbol or
  pass one that is absent. Count definitions using compiler output or a
  scanner that understands both constructs.
  [Object symbol scan](../tools/meh-tools/audit_runtime.meh#L91)

### Verification

A freshly bootstrapped compiler reproduced the sibling diagnostic and HTTP/2
window findings on Darwin ARM64. Isolated runs of the URI and symbol-scanning
functions reproduced both tool findings. Shape lint, framed language-server
stdio, HTTP/2 and JSON regressions passed. Concatenated gzip members, TAR
extraction with either destination spelling, and the scoped-coroutine and
deinitialiser leak checks also passed.

At the audited revision the float-key suite passed all 44 checks on each of
Darwin ARM64 and AMD64. Both widths retained signed-zero and NaN behaviour.
The compiler rejected record and tuple keys. Whole-map equality failed to
compile on Darwin ARM64 and compared identity on Darwin AMD64. The lifetime,
BSD assembly, TLS and file-publication findings come from source inspection.
WASI was outside this acceptance run.
