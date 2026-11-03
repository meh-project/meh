#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: cache_source_cycles_test.sh COMPILER FROZEN_STDLIB}
stdlib=${2:?frozen standard library required}
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
temporary_root=${TMPDIR:-"$root/.bench-work"}
mkdir -p "$temporary_root"
tmp=$(mktemp -d "$temporary_root/meh-cache-source-cycles.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Source cycle artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/source"
printf 'fn main() int64 { ret 17 }\n' > "$tmp/source/main.meh"
# Directory aliases are unrelated to the selected source. Following both
# recursively expands the same directory exponentially before cache lookup.
ln -s . "$tmp/source/a"
ln -s . "$tmp/source/b"
find "$tmp/source" "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" >> "$tmp/frozen.sha256"
shasum -a 256 "$0" >> "$tmp/frozen.sha256"
limit=$(command -v gtimeout || command -v timeout)
export MEH_CACHE_DIR="$tmp/cache" MEH_BACKEND=
unset MEH_LEAK MEH_MEMORY_STATS MEH_CORO_STATS MEH_PROFILE_OUTPUT MEH_CORO_TRACE_OUTPUT
build() { "$limit" -k 2 "${MEH_CACHE_CYCLE_LIMIT:-30}" "$compiler" build "$tmp/source/main.meh" --stdlib "$stdlib" --runtime none --static-runtime --static-stdlib --linker=mld -o "$tmp/program"; }
build > "$tmp/cold.log" 2>&1 || { status=$?; cat "$tmp/cold.log" >&2; printf 'cold build failed (exit %s)\n' "$status" >&2; exit "$status"; }
actual=0; "$tmp/program" || actual=$?
[ "$actual" = 17 ]
build > "$tmp/warm.log" 2>&1 || { status=$?; cat "$tmp/warm.log" >&2; printf 'warm build failed (exit %s)\n' "$status" >&2; exit "$status"; }
grep -Fq "BUILD $tmp/program: up to date (cached)" "$tmp/warm.log"
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
printf 'ok cyclic source directories, executable result and warm cache reuse\n'
