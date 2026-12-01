# Contributing to Meh

Contributions, bug reports, and documentation fixes are welcome.

## Getting Started

1. Clone the repository and ensure an installed `mehc` compiler is on your `PATH`.
2. Build the compiler from source:
   ```sh
   mehc build ./mehc --stdlib ./stdlib --static-runtime --static-stdlib --force
   ```
3. Check a module or tool before submitting changes:
   ```sh
   ./mehc/mehc check <path> --stdlib ./stdlib
   ```

## Guidelines

* **Keep changes focused:** Prefer small, self-contained patches over sweeping refactors.
* **Match the style:** Follow the existing Meh formatting (tabs for indentation) and module conventions.
* **Test your changes:** Run the relevant compiler, stdlib, or tool tests before opening a pull request.
* **Keep docs and binaries out of commits:** Do not commit compiled binaries, archives, or generated `build/`/`dist/` artefacts.

## Pull Requests

* Open a pull request against `main` with a clear summary of what changed and why.
* Mention which platforms/targets and tests you ran.
