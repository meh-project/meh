# Wish list

Deferred language, toolchain and compiler ideas.

## Language design

- **First-class tuple types:** generic inference already supports tuple
  arguments and channel payloads. Define explicit tuple type syntax and ABI
  contracts for globals, fields, interface parameters and C-boundary values.
  The parser still expects a named type for explicit channel element types;
  keep these language-design additions separate from backend coverage.
- **Managed fields in untagged unions:** unions have no discriminator, so
  cleanup cannot identify the active overlapping arm. Supporting managed
  payloads requires a language and ABI change; use tagged `variant` values for
  managed cases.

## Toolchain compatibility

- **Reconcile the native runtime audit:** its Darwin signal-setup prohibition
  rejects the existing `_sigaction` calls in `context_darwin_arm64.s`. This
  predates the bootstrap extraction; retain the check until the runtime policy
  and assembly implementation have been reconciled.
- **Reconcile Apple weak-symbol reference controls:** investigate the unchanged
  weak-absolute `auto` override and weak-override masking/live assertions, which
  fail against Apple ld before comparing Meh output. Retain the independent
  assertions; see [source-isolation evidence](../../meh-docs/audits/remaining-defects-2026-11-02.md).
- **Complete Ennui integration:** implement startup, ABI and memory handling
  using Ennui's canonical SDK definitions.
- **Finish WASI support later:** reconcile platform module overrides, missing
  OS declarations and runtime/frame-pointer capabilities. Keep this outside
  current native compiler-build acceptance; supply `FileInfo`, `StatInfo`, `Cwd` and a valid frame-pointer capability before hosted WASI acceptance.
- **Complete shared ARM64 consumers:** integrate the shared module into `mas`
  and `mob`. Independently validate additional instruction forms; keep
  optimisation, layout and object-format
  records with consumers. See the [assembler TODO](../tools/mas/TODO.md).
- **Complete broader native acceptance:** after the user's audits, run the
  expanded object/ABI, ownership, debug/unwind, sanitiser and foreign-source
  matrices. Preserve explicit
  LLVM/alternative-linker choices and lazy foreign-compiler selection. Keep
  Apple ld as the general default until `mld` parity is signed off.
- **Bring native object emission to amd64:** after the current ARM64 work,
  apply the same structured lowering and native-object process to amd64.
  Implement only instruction forms required by Meh lowering, calling
  conventions and runtime; choose efficient encodings and combinations for
  those needs, and extend the subset when concrete requirements arise.
  Independently validate encoding, decoding, operands, formatting and fixups
  before integration. Eliminate mandatory `llvm-mc` and LLVM code-generation
  preparation from normal amd64 builds, while retaining explicit LLVM and
  compatible optional linkers using each target's established dialect.
  Preserve ABI, ownership, optimisation, debug/unwind information and static/
  dynamic policies; repeat object/reference, library, self-host and installed
  acceptance checks.
- **Validate additional foreign compiler dialects:** validate compile, link and
  cross-target behaviour before adding translations beyond the current
  Clang-style arguments. Preserve independent `--cc`/`--cxx` and `CC`/`CXX`
  selection, compatible wrappers and lazy tool resolution.

- **Extend hosted target acceptance:** rerun Linux runtime-symbol retention and application links with current code, and full Windows/BSD application links and execution with suitable sysroots. Validate WASI compiler-rt and module/runtime capabilities separately.
- **Finish experimental Mach-O linker parity:** cover weak-symbol subtraction, weak TLS, TLS initialiser/pointer sections, personalities, LSDA and unwind ranges crossing atom boundaries against Apple controls.
- **Extend native outputs beyond Darwin:** integrate ELF/POOKA writers and internal linking incrementally; prove cold/warm, shared/static, installed and self-host behaviour without implicit external build tools.

## Compiler maintenance

- **Improve the remaining libmehscript C wrapper:** preserve its embedding ABI
  while reducing the optional foreign-code dependency.
- **Review hardcoded compiler strings:** later, audit repeated strings and
  introduce named constants where shared meaning, reduced duplication and
  clearer names improve readability.

