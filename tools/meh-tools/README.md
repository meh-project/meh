# Meh repository tools

Build `meh-tools` through the root `mehkfile`, or build this source directory
with a current compiler. It generates compiler manifests and audits runtime
symbol declarations.

From the compiler root:

```sh
MEH_ROOT="$PWD" tools/meh-tools/meh-tools generate-intrinsics mehc/intrinsics.json
MEH_ROOT="$PWD" tools/meh-tools/meh-tools gi mehc/intrinsics.json
MEH_ROOT="$PWD" tools/meh-tools/meh-tools audit-runtime-symbols --check
```

`generate-runtime-types` (`grt`), `generate-targets` (`gt`) and
`generate-toolchain-catalog` (`gtc`) accept their existing manifest path
arguments. `audit-runtime-symbols` is also available as `ars`; its `--compiler`,
repeatable `--target` and repeatable `--define` options are passed to the C++
preprocessor. Paths resolve from `MEH_ROOT` when set, otherwise from the nearest
compiler checkout.
