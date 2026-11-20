#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: cache_library_clear_test.sh COMPILER [STDLIB]}
stdlib=${2:-$root/stdlib}
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-cache-library-clear.XXXXXX")
work=$(CDPATH= cd -- "$work" && pwd -P)
cleanup() { status=$?; if [ "$status" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$work"; else printf 'Cache clear artefacts: %s\n' "$work" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
export MEH_CACHE_DIR="$work/cache"
mkdir -p "$work/project" "$work/outside" "$MEH_CACHE_DIR/build/unrelated"
printf 'fn main() { println("cache clear") }\n' > "$work/project/main.meh"
build() { sample=$1; set --; [ "$sample" != refreshed ] || set -- --force; "$compiler" build "$work/project/main.meh" --stdlib "$stdlib" --static-runtime --static-stdlib -o "$work/project/check" "$@" > "$work/$sample.log" 2>&1 || { cat "$work/$sample.log" >&2; exit 1; }; }
build cold
build warm
grep -Fq 'up to date (cached)' "$work/warm.log"
[ -n "$(find "$MEH_CACHE_DIR/runtime-static" -name '*.a' -print)" ]
for category in runtime stdlib tool-images; do
	mkdir -p "$MEH_CACHE_DIR/$category/stale" "$MEH_CACHE_DIR/build$MEH_CACHE_DIR/$category/stale"
	printf 'library\n' > "$MEH_CACHE_DIR/$category/stale/marker"
	printf 'record\n' > "$MEH_CACHE_DIR/build$MEH_CACHE_DIR/$category/stale/marker"
done
printf 'other project\n' > "$MEH_CACHE_DIR/build/unrelated/marker"
printf 'outside\n' > "$work/outside/marker"
ln -s "$work/outside" "$MEH_CACHE_DIR/diagnostic-providers"
for category in modules plugins; do mkdir -p "$MEH_CACHE_DIR/$category"; printf 'retained\n' > "$MEH_CACHE_DIR/$category/marker"; done
(cd "$work/project" && "$compiler" cache clear) > "$work/clear.log" 2>&1
[ -z "$(find "$MEH_CACHE_DIR/runtime-static" -name '*.a' -print)" ]
for category in runtime stdlib tool-images; do
	[ ! -e "$MEH_CACHE_DIR/$category/stale/marker" ]
	[ ! -e "$MEH_CACHE_DIR/build$MEH_CACHE_DIR/$category/stale/marker" ]
done
[ ! -L "$MEH_CACHE_DIR/diagnostic-providers" ]
[ -f "$work/outside/marker" ]
[ -f "$MEH_CACHE_DIR/build/unrelated/marker" ]
for category in modules plugins; do [ -f "$MEH_CACHE_DIR/$category/marker" ]; done
[ "$("$work/project/check")" = 'cache clear' ]
build refreshed
grep -Fq 'libmeh_runtime.a: compiling' "$work/refreshed.log"
[ "$("$work/project/check")" = 'cache clear' ]
printf 'Cache clear removes generated libraries, tool snapshots and records while preserving unrelated outputs\n'
