# Getting started

See [Installation](installation.md) for toolchain prerequisites, installation
prefixes and cross-compilation requirements. From a compiler checkout with a
working compiler:

```sh
mehc check
mehc build
mehc install
```

For a fresh native bootstrap, run these from the compiler checkout:

```sh
../meh-bootstrap/start.sh
../meh-bootstrap/mehc install
```

Add the installed `bin` directory to `PATH` (normally `$HOME/.local/meh/bin`
for a regular user). Create and run a programme:

```sh
mehc new hello
cd hello
mehc build
./hello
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

Inspect a source directory's required Meh modules with `mehc modules <dir>`;
add `--json` for sorted namespaces and source paths as structured data. From
this checkout, use `mehc modules mehc`. The command follows source imports
without building targets or running hooks.
