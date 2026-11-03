#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: cache_output_kinds_test.sh COMPILER FROZEN_STDLIB [native|llvm]}
stdlib=${2:?frozen standard library required}
backend=${3:-native}
case "$backend" in native) export MEH_BACKEND=; linker=mld ;; llvm) export MEH_BACKEND=llvm; linker=/usr/bin/ld ;; *) printf 'unsupported backend: %s\n' "$backend" >&2; exit 2 ;; esac
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
temporary_root=${TMPDIR:-"$root/.bench-work"}
mkdir -p "$temporary_root"
tmp=$(mktemp -d "$temporary_root/meh-cache-output-kinds.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Cache output kind artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/archive" "$tmp/shared" "$tmp/out"
printf '@mod cache_archive\nfn Value() int64 { ret 17 }\n' > "$tmp/archive/main.meh"
printf '@mod cache_shared\nfn Value() int64 { ret 23 }\n' > "$tmp/shared/main.meh"
cat > "$tmp/shared/mehkfile" <<'MEH'
@inc mehk
fn targets()
{
	p = mehk.Project("local/cache-shared")
	l = p.SharedLibrary("cache_shared")
	l.Source("main.meh")
	mehk.AddProject(p)
}
MEH
find "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" >> "$tmp/frozen.sha256"
limit=$(command -v gtimeout || command -v timeout)
unset MEH_LEAK MEH_MEMORY_STATS MEH_CORO_STATS MEH_PROFILE_OUTPUT MEH_CORO_TRACE_OUTPUT
for kind in archive shared; do
 export MEH_CACHE_DIR="$tmp/cache-$kind"
 output="$tmp/out/libcache_$kind.lib"
 if [ "$kind" = shared ]; then output="$tmp/out/libcache_shared.dylib"; fi
 header="$tmp/out/cache_$kind.h"
 build() { "$limit" -k 5 90 "$compiler" build "$tmp/$kind" --stdlib "$stdlib" --runtime none --static-runtime --static-stdlib --linker "$linker" --emit-asm -o "$output" "$@"; }
 build --force > "$tmp/$kind-first.log" 2>&1 || { cat "$tmp/$kind-first.log" >&2; exit 1; }
 shasum -a 256 "$output" "$header" "$output.s" > "$tmp/$kind-output.sha256"
 find "$MEH_CACHE_DIR" -name '*.entry' -type f -exec shasum -a 256 {} + > "$tmp/$kind-entries.sha256"
 test -s "$tmp/$kind-entries.sha256"
 find "$MEH_CACHE_DIR" -name '*.entry' -type f -exec stat -f '%N:%i:%m:%c:%z' {} + > "$tmp/$kind-entry-stat"
 for action in missing corrupt; do
  if [ "$action" = missing ]; then rm "$output" "$header" "$output.s"; else
   printf wrong > "$output"; printf wrong > "$header"; printf wrong > "$output.s"
  fi
  build > "$tmp/$kind-$action.log" 2>&1 || { cat "$tmp/$kind-$action.log" >&2; exit 1; }
  grep -Fq "BUILD $output: up to date (cached)" "$tmp/$kind-$action.log"
  shasum -a 256 -c "$tmp/$kind-output.sha256" > "$tmp/$kind-$action.verify.log"
  shasum -a 256 -c "$tmp/$kind-entries.sha256" > "$tmp/$kind-$action.entries.log"
  find "$MEH_CACHE_DIR" -name '*.entry' -type f -exec stat -f '%N:%i:%m:%c:%z' {} + > "$tmp/$kind-entry-stat-after"
  cmp "$tmp/$kind-entry-stat" "$tmp/$kind-entry-stat-after"
 done
 printf 'ok %s cache restores image, header and assembly without rewriting entries\n' "$kind"
done
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
