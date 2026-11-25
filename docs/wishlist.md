# Wish list

Deferred language, toolchain and compiler ideas. The [TODO](../TODO.md)
tracks the committed release targets and outstanding work.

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
  assertions; see [source-isolation evidence](../../meh-docs/compiler-status.md).
- **Extend ARM64 coroutine frame recovery:** investigate recovery for frames
  whose layout or roots fall outside the current relocation proof.
- **Complete shared ARM64 consumers:** integrate the shared module into `mas`
  and `mob`. Independently validate additional instruction forms; keep
  optimisation, layout and object-format
  records with consumers. See the [assembler TODO](../tools/mas/TODO.md).
- **Validate additional foreign compiler dialects:** validate compile, link and
  cross-target behaviour before adding translations beyond the current
  Clang-style arguments. Preserve independent `--cc`/`--cxx` and `CC`/`CXX`
  selection, compatible wrappers and lazy tool resolution.
- **Explore Windows hosted builds:** validate application linking and execution
  with a matching SDK.
- **Extend Mach-O weak-symbol parity:** cover weak-symbol subtraction and weak
  TLS against Apple reference outputs.

## Compiler maintenance

- **Improve the remaining libmehscript C wrapper:** preserve its embedding ABI
  while reducing the optional foreign-code dependency.
- **Review hardcoded compiler strings:** later, audit repeated strings and
  introduce named constants where shared meaning, reduced duplication and
  clearer names improve readability.

