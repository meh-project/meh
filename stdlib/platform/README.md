# Platform directories

`@inc platform` provides `CacheDir()`, `ConfigDir()`, `DataDir()` and
`StateDir()`, each returning `string, error`. These are user-level base paths:
callers append their application name and create directories when needed.
Resolution does not check existence or permissions, or create anything.

| Function | Linux and FreeBSD/NetBSD/OpenBSD | macOS |
|---|---|---|
| `CacheDir` | `XDG_CACHE_HOME`, default `~/.cache` | `~/Library/Caches` |
| `ConfigDir` | `XDG_CONFIG_HOME`, default `~/.config` | `~/Library/Application Support` |
| `DataDir` | `XDG_DATA_HOME`, default `~/.local/share` | `~/Library/Application Support` |
| `StateDir` | `XDG_STATE_HOME`, default `~/.local/state` | `~/Library/Application Support` |

Absolute XDG overrides are returned unchanged. Empty, unset or relative
overrides are ignored, following the [XDG specification](https://specifications.freedesktop.org/basedir/0.8/).
macOS ignores XDG overrides. Fallbacks require an absolute, non-empty `HOME`;
no shell expansion, filesystem canonicalisation or account-database lookup is
performed. A valid XDG override does not require `HOME`. Environment values
are read on every call. Errors return an empty path and a descriptive error.

WASI and other unsupported targets return explicit errors. Browser OPFS
integration is deferred until Meh has a filesystem adapter; localStorage-backed
configuration may be considered with that adapter. No synthetic browser paths
are returned in this version.

WASI has its own `build.OS()` value (`wasi`), independent of its `wasm32` or
`wasm64` architecture. The current runtime targets wasm32; recognising wasm64
does not imply a complete wasm64 runtime or compiler port.

## Tests

Run the native tests with `mehc test --runtime full tests/toolchain/platformpkg.meh`.
`bash tests/toolchain/platform_targets_test.sh` checks native target compilation
and WASI identity/source selection. Cross-compilation is not a substitute for
runtime testing on Linux or the BSDs; the native tests were verified on macOS.
