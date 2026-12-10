#!/bin/sh
set -eu
compiler=${1:?usage: runtime_cache_directory_test.sh COMPILER FROZEN_STDLIB}
stdlib=${2:?frozen standard library required}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
temporary_root=${TMPDIR:-"$root/.bench-work"}
mkdir -p "$temporary_root"
tmp=$(mktemp -d "$temporary_root/meh-runtime-cache-directory.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$tmp"; else printf 'Runtime cache directory artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/unit"
cp "$root/tests/toolchain/fixtures/runtime_cache_directory/"*.meh "$tmp/unit/"
sed -e 's/os.Mkdirall(/auditMkdirall(/g' -e 's/os.OpenFd(/auditOpenFd(/g' -e 's/os.SetCloseOnExec(/auditSetCloseOnExec(/g' -e 's/flock(/auditFlock(/g' -e 's/os.Close(/auditClose(/g' -e 's/buildWorkspace(/auditBuildWorkspace(/g' "$root/mehc/build/cache/build_runtime_cache.meh" > "$tmp/unit/directory.meh"
{ printf '@mod mehc\n@inc os\n'; sed -n '/^fn buildCachedDiagnosticProviders(/,/^}/p' "$root/mehc/build/driver/runtime_providers.meh" | sed -e 's/os.Mkdirall(/auditMkdirall(/g' -e 's/os.OpenFd(/auditOpenFd(/g' -e 's/os.SetCloseOnExec(/auditSetCloseOnExec(/g' -e 's/flock(/auditFlock(/g' -e 's/os.Close(/auditClose(/g'; } > "$tmp/unit/providers.meh"
"$compiler" script --stdlib "${stdlib:-$root/stdlib}" "$root/tests/toolchain/localise_compiler_fixture.meh" "$tmp/unit"
find "$tmp/unit" "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" >> "$tmp/frozen.sha256"
limit=$(command -v gtimeout || command -v timeout)
unset MEH_LEAK MEH_MEMORY_STATS MEH_CORO_STATS MEH_PROFILE_OUTPUT MEH_CORO_TRACE_OUTPUT
for backend in ${MEH_RUNTIME_CACHE_BACKENDS:-native llvm}; do
 selection=; linker=mld
 if [ "$backend" = llvm ]; then selection=llvm; linker=${MEH_TEST_LLVM_LINKER:-/usr/bin/ld}; fi
 MEH_BACKEND="$selection" MEH_CACHE_DIR="$tmp/cache" "$limit" -k 5 90 "$compiler" build "$tmp/unit" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --linker "$linker" --force -o "$tmp/test" > "$tmp/$backend.build.log" 2>&1 || { cat "$tmp/$backend.build.log" >&2; exit 1; }
 mkdir "$tmp/data-$backend"
 MEH_LEAK=1 "$limit" -k 2 15 "$tmp/test" "$tmp/data-$backend" > "$tmp/$backend.run.log" 2>&1 || { cat "$tmp/$backend.run.log" >&2; exit 1; }
 cat "$tmp/$backend.run.log"
 grep -Eq '^ok runtime cache directory \([0-9]+ checks\)$' "$tmp/$backend.run.log"
 grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/$backend.run.log"
done
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
