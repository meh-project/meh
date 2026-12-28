# Workspace housekeeping

- Use `/tmp/meh-build` as the single temporary build and validation workspace.
  The repository's `build` path may be a compatibility symlink to it.
  Export `TMPDIR=/tmp/meh-build` for validation tools that honour `TMPDIR`.
- Clean obsolete contents when tasks change. Do not accumulate per-checkpoint
  caches, source snapshots or completed test directories.
- Stay below 5 GB (5,000,000,000 bytes). Warn at 4 GB.
- Run `sh scripts/check-build-size.sh` before and after large validation runs.
  At the limit, clear obsolete generated work before starting another build.
- Preserve live jobs, required comparison inputs and the latest verified compiler.
- Use `--cache-compiler-epoch <tag>` during iterative `./mehc` rebuilds when
  compiler cache compatibility is unchanged; run a clean build without a shared
  epoch for final verification.
- Keep `TODO.md` limited to concrete implementation items; omit generic
  verification, measurement, or QA checklist bullets.
- Keep permanent documentation at the broad capability and public-contract level.
  Do not add reports for individual features or implementation milestones.
  Explain changes, reasoning and verification in Git commit messages; keep
  temporary test evidence in the build workspace, not `meh-docs`.
- Use Go instead of Ruby for little utilities.
- Keep `./package` focused on two-stage compiler bootstrapping and packaging
  the supported platforms, runtime bundles, macOS `.pkg` installers (when
  `MEH_TEAM_ID` is set), VSCode `.vsix`, and `meh-docs` (skipping existing
  archives). Keep `./release` focused purely on releasing: calling `mehlease`
  on both `meh-docs` and `meh` (never invoking `mehc` or `./package`).
- Keep release acceptance and stress-test gates in `scripts/release-gate.sh`,
  never called by `./package` or `./release`.
- Whenever a change touches `mehkfile`, `mehc/mehkfile`, `package`,
  `scripts/release-manifest.*`, runtime/memory policies, or shared-library
  staging, run a host packaging smoke check (`mehc package . --format tgz
  --force` plus `scripts/check-package-smoke.sh`, and verify `./package`
  bootstrap) before creating or moving a release tag.
- Run `sh scripts/check-cross-targets.sh` with a freshly built `mehc` from the
  exact commit being tagged (passing `--check-docs` whenever `stdlib/` changed)
  before creating or moving a release tag, or after changing platform-specific
  files, optional providers, or native backends. Ensure cross-checks cover
  `tools/ms` on `windows/x86_64` (exercising `socket`, `net`, and `script/*`)
  in addition to `mehc` and `runtime+stdlib`.
- In `mehc/amd64/`, keep Windows `extern fn` call bridges (`windowsBridges`)
  and trusted scalar `runtime` extern leaf checks active for all hosted builds
  (`verifyRuntime or self.hostedRuntime`), not only `verifyRuntime`, because
  non-runtime builds (`libmeh_net`, `tools/ms`) compile local `runtime` helpers
  that call Win32/Winsock externs.
- When moving a release tag or updating `stdlib` APIs, regenerate and commit
  `meh-docs/reference/` and move the matching tag in `meh-docs` as well.
- Check compiler build-performance changes and release candidates with
  `scripts/check-static-build-time.sh` against a pinned known-good revision
  and matching builder. Review regressions before advancing that baseline.
- Resolve cross-target sysroots from installed `mehc` toolchain plugins
  (`MEH_PLUGIN_DIR`, `XDG_CACHE_HOME/meh/plugins`, `$HOME/.cache/meh/plugins`)
  when explicit sysroot overrides are unset.
- Work in a single thread without spawning subagents unless explicitly
  requested, to keep token and quota usage low.
- Run Meh test packages with `export TMPDIR=/tmp/meh-build && mehc test <file> --stdlib ./stdlib`
  (not `mehc run`, which produces a library for test packages).
- In `stdlib/runtime/`, guard `int64`/`uint64` overflow before allocation or
  capacity-doubling arithmetic (using `runtimeMaxInt64`) and guard nil pointers
  (`addr == 0`) at runtime entry points.
- Parenthesise non-trivial calculations, bitwise/shift operations, and compound
  comparisons explicitly rather than relying on operator precedence; prefer
  extra parentheses over too few.
