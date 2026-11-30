# Meh for VS Code

Open a Meh project folder to get diagnostics, completion, signature help,
navigation, rename and formatting. Install the Meh toolchain with `mehlange`
beside `mehc`, or put both executables on `PATH`.

| Setting | Purpose |
| --- | --- |
| `meh.compiler` | Select the compiler for check, build, run, test and bench. |
| `meh.languageServer.path` | Select a language server executable explicitly. |
| `meh.target` | Select the compiler target used for editor analysis. |
| `meh.shape.formatOnly` | Skip missing-import fixes. |
| `meh.shape.fixCaseTypos` | Correct unambiguous call-name case errors. |
| `meh.shape.paranoid` | Make discarded return values explicit. |

**Meh: Format Workspace** previews changes across folders and includes unsaved
buffers. Use **Meh: Restart Language Server** after changing the executable.
When the server is unavailable, the extension provides a local outline and
formats through `mehc shape`.
