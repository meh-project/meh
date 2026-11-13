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
- Make one consolidated documentation update per milestone: a grouped cluster
  of operations that is implemented, stable and improved. Keep interim status
  and test details in Git or temporary workspace notes, not `meh-docs`.
