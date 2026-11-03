# Meh for Visual Studio Code

Syntax highlighting and editor commands for the Meh language. This extension
lives in the Meh repository but is built and packaged independently.

## Features

- Syntax highlighting (keywords, types, strings, numbers, comments, `@` directives).
- Outline and breadcrumbs: functions, constants, mutable globals, classes,
  structs, enums, variants, capabilities, interfaces and extensions, with
  relevant nested members and signatures.
- `Meh: Check` — runs `mehc check` and shows compiler errors and warnings as editor diagnostics.
- `Meh: Build`, `Meh: Run`, `Meh: Test` and `Meh: Bench` — run the respective
  `mehc` command for the active file in an integrated terminal.
- `Meh: Format with mehshape` — formats the active file, and `editor.formatOnSave`
  is enabled for Meh files out of the box when `mehshape` is on `PATH` (or configured).
- `Meh: Format Workspace with mehshape` — runs mehshape recursively over the
  whole workspace folder, rewriting every `.meh` file under it.

## Settings

- `meh.compiler` and `meh.shapeBinary` — override the `mehc`/`mehshape` binaries.
- The mehshape options are exposed as GUI toggles, applied to both document
  formatting and the workspace command:
  - `meh.shape.paranoid` — rewrite discarded returns to `_ = call()` (`-P`).
  - `meh.shape.recursive` — process directories recursively (`-r`; the workspace
    command always recurses).
  - `meh.shape.formatOnly` — skip the missing-`@inc` fixer (`-F`).
  - `meh.shape.fixCaseTypos` — correct case typos in bare calls (`-c`).

## Requirements

- `mehc` on `PATH` for the check/build/run/test/bench commands.
- `mehshape` on `PATH` for formatting.

## Packaging

From this directory, `npm install -g @vscode/vsce` and `npm run package`
produces a `.vsix`. Packaging and publication are explicit standalone steps;
they are not part of the compiler build, install or release workflow.
