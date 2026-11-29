# Module releases and reproducible builds

A module declares its identity, Meh version and direct requirements in `meh.mod`. A normal build resolves releases and records their exact versions and archive SHA-256 digests in `meh.lock`. Use `mehc build --locked` to preserve both files. It may download an absent locked release and verifies its digest. Use `--offline` to require verified local releases and disable dependency discovery and downloads. Both modes honour the root module's local aliases. An alias overrides the corresponding cached release and has no release checksum.

Use repeated `target OS/ARCH` declarations to restrict supported targets. Without them, the package declares support for every target. Use `docs RELATIVE_PATH` to identify a guide or a generated semantic API document inside the release. A top-level `README.md` is discovered by default.

Run `mehc modules --packages [--json] [--target OS/ARCH] PATH` to inspect the verified graph. The `meh-packages/v1` response includes origins, direct requirements, target compatibility, locked versions and digests, and documentation locations with SHA-256 digests.

`mehc dist` prepares release archives and `dist/manifest.json` from SemVer Git tags. Each release entry includes its archive digest, Meh version, supported target triples and available documentation metadata. Publish the manifest and archives together on the static release host, or make the corresponding Git tags available. Documentation travels inside the verified archive. Editing the working tree after tagging leaves published documentation unchanged.
