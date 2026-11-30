# Getting started

See [Installation](installation.md) for toolchain prerequisites, installation
prefixes and cross-compilation requirements. From a compiler checkout with a
working compiler:

```sh
mehc check
mehc build
mehc install
```

If you have no working compiler, start with a compatible release binary.

Add the installed `bin` directory to `PATH` (normally `$HOME/.local/meh/bin`
for a regular user). Create and run a programme:

```sh
mehc new hello
cd hello
mehc run .
```

Or build a single source file:

```sh
mehc check hello.meh
mehc build hello.meh
./hello
```

Use `mehc --help` for commands and `mehc doctor -T os/arch` to check a target
link path. Use `--stdlib <path>` to select an external standard-library tree.
Full language documentation and tutorials live in the separate meh-docs
checkout; they are unnecessary for building, installation or packaging.

For independently buildable subprojects, see the runnable
[hierarchical mehkfile example](../../meh-docs/components/examples/build/hierarchy/README.md).

CLI flags supply settings to all selected plans; explicit mehkfile declarations
override them locally. Add `--override` when explicit CLI flags should win.
Use `mehc plan --json .` to inspect the effective target and policy before
building. Run a named project binary with `mehc run . --binary hello -- arg`.
The `--` separates application arguments from compiler options.

Build and run refresh outputs they own. Use `--force` to replace an unrelated
regular file at the chosen destination. Use `mehc clean --dry-run .` to preview
removal of owned outputs. Clean preserves user files in build directories.

## Expression evaluation

Operators bind in the following order, from tightest to loosest. Operators on
the same row associate left to right, except prefix operators, which nest from
right to left. Parentheses override precedence.

| Level | Operators |
| --- | --- |
| Postfix | Calls, member selections, indexes and slices |
| Prefix | `!`, `-`, `~`, `<-` |
| Multiplicative | `*`, `/`, `%` |
| Additive | `+`, `-` |
| Shift | `<<`, `>>` |
| Comparison | `<`, `<=`, `>`, `>=`, `has` |
| Equality | `==`, `!=` |
| Bitwise AND | `&` |
| Bitwise XOR | `^` |
| Bitwise OR | `\|` |
| Logical AND | `and` |
| Logical OR | `or` |

Eager operands and call arguments evaluate left to right. A call evaluates its
callee or method receiver before its arguments. `and` and `or` skip their right
operand when the left operand determines the result.

An assignment evaluates its field receiver or indexed container and index once,
before the right-hand side. A compound assignment then reads the current value
at that location and stores the result. If `rhs()` sets `box.n` to 99 and returns
3, `box.n += rhs()` stores 102.

## Optimisation policy

Use `--opt` to select a goal for native code generation:

- `none` runs the lowering and verification required for correct code.
- `balanced` applies inexpensive speed improvements with predictable compile
  time and bounded code growth. It unrolls small, straight-line integer loops
  when constant bounds and a constant stride give an exact trip count and the
  body fits a fixed growth budget.
- `speed` spends more analysis on likely run time. Consider trip count, code
  growth, calls and register pressure before expanding a loop or function.
  For fixed-trip integer loops it keeps the loop when the body already puts
  pressure on registers. It can expand longer loops with simple bodies.
- `size` minimises the emitted bytes. Compare instructions, auxiliary tables
  and padding. Prefer compact loops and shared code when they cost fewer bytes.
  For small call-free functions, the native AMD64 and ARM64
  producers can compare a rolled loop with its expanded encoding.

These are the goals for both native backends. See the [roadmap](../TODO.md) for
policy work still in progress.

Inspect a source directory's required Meh modules with `mehc modules <dir>`;
add `--json` for sorted namespaces and source paths as structured data. From
this checkout, use `mehc modules mehc`. The command follows source imports
without building targets or running hooks.

## Editor support

Install the Meh VS Code extension and a matching toolchain. The extension looks
for `mehlange` beside the executable selected by `meh.compiler`, then on
`PATH`. Set `meh.languageServer.path` to select a different binary. Open a
folder to include unopened sources in workspace symbols, references and rename.
Select **Meh: Restart Language Server** after changing the executable.
For an `if` chain that compares one variable with distinct literals, open the
`match-chain` advisory and choose **Replace if chain with match**.

Other LSP clients can launch the same server over stdio. For example, an editor
with a JSON language-server configuration can use these settings:

```json
{
  "command": "mehlange",
  "args": [],
  "transport": "stdio",
  "filetypes": ["meh"],
  "initializationOptions": {
    "target": "darwin/arm64",
    "shape": { "formatOnly": false, "fixCaseTypos": false, "paranoid": false }
  }
}
```

Omit `target` to use the host target. Clients should send incremental document
changes with UTF-16 positions, workspace folder changes, and watched-file
notifications for Meh sources, `meh.mod` and `meh.lock`. The server returns versioned edits. Clients
should check the document version before applying them.
