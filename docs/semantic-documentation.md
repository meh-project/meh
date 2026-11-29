# Semantic documentation

Run `mehdoc PATH` to write a Markdown reference for the public declarations
in a source file or directory and its loaded project modules. The default path
is the current directory. Choose the target with `--target OS/ARCH` and the
standard library with `--stdlib PATH`. Analysis errors fail the command.

```sh
mehdoc --format html . > api.html
mehdoc --format json . > api.json
```

The HTML and Markdown documents have a module index and anchors for individual
declarations. Within documentation comments, surround an example reference
such as `left.Read` with backticks to link it to an exported declaration.
Unqualified names refer to declarations in the current module.

The JSON schema identifier is `mehdoc/v1`. Each module contains declarations
with a qualified ID, kind, signature, comment, source path, one-based line
number and relationships. Relationship targets use the same ID as their
destination declaration. Editors can display the signature and comment on
hover and use the source and line for navigation.

The compiler exposes the same report through `mehc docs --format json PATH`.
Invoking `mehc docs PATH` produces the original playground JSON array.
`mehdoc` uses its sibling compiler when installed. Set `MEHC` to select a
specific compiler while developing the toolchain.
