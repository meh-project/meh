# Hierarchical build plans

From the repository root:

```sh
mehc plan examples/build/hierarchy
mehc build examples/build/hierarchy
examples/build/hierarchy/app/hello
mehc clean examples/build/hierarchy
```

The grouping root builds `tools/deep`, then `tools`, then `app`. Each child can
also be built, planned or cleaned directly. Only declared children are visited;
settings, sources, hooks and output paths belong to each child's own mehkfile.
Use `mehk.ParentFirst()` to build a node's targets and `after()` before its
children. Clean always visits the parent first. Hierarchical builds reject
`--output`; declare each target's output in its own plan.

Command-line options apply to every selected plan: `mehc build
examples/build/hierarchy --static` supplies static linking to all children.
Explicit declarations in each child's mehkfile take precedence locally. Add
`--override` to give explicitly supplied CLI flags priority instead. A target's
`Static()` declaration stays within its own mehkfile.
