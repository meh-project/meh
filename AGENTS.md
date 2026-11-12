# Workspace housekeeping

- Keep `build/` below 5 GB (5,000,000,000 bytes). Warn at 4 GB.
- Run `sh scripts/check-build-size.sh` before and after large validation runs.
  At the limit, clear obsolete generated work before starting another build.
- Remove completed disposable test directories and caches. Preserve live jobs,
  required comparison inputs and the latest verified compiler.
