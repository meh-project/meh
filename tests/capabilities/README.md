# Capability acceptance tests

Run from the repository root with fresh bootstrap and self-hosted compilers:

```sh
bash tests/toolchain/capabilities_test.sh bootstrap/build/v0/mehc bootstrap/mehc
```

Omit the second argument to build a self-hosted compiler in a temporary directory.
The suite needs LLVM `opt` and `llc`; `LLVM_OPT` and `LLVM_LLC` can select them.
All generated sources, binaries and caches are temporary.

- Tests class and dynamic interface membership, extensions, generic instances,
  imported capabilities and explicit/inferred constraints.
- Tests nil, wrapped nil, short-circuiting, single evaluation, temporary
  destruction, callable classes, copying, collections, dispatch and concrete match.
- Rejects invalid declarations, operands, value types, hidden dynamic generic
  requirements and attempts to use additional methods after a successful query.
- Compares capability AST dumps, tests formatter round trips and runs script-mode membership checks.
- Generates 70 interfaces to exercise bit 63 and multiple mask words, and checks
  that reversing declarations preserves descriptor contents.
- Inspects unoptimised IR for folding, nil guards, shared descriptors and unchanged
  object/interface layouts. Verifies and compiles Linux, macOS, BSD and WASI IR.

Native fixtures run at `--opt=debug` and `--opt=size`. Unoptimised executable linking in the
bootstrap compiler retains unrelated unresolved TSan hooks; unoptimised IR is
verified and compiled to objects instead. Cross-target checks do not run binaries
or claim WASI runtime support.

The accompanying user example is [capabilities.meh](../../examples/types/capabilities.meh).
