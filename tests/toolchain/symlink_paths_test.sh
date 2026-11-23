#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: symlink_paths_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-symlink-paths.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Symlink path artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir -p "$tmp/tree with spaces/actual/deep"
fixture="$tmp/tree with spaces"
physical=$(CDPATH= cd -- "$fixture" && pwd -P)
touch "$fixture/file" "$fixture/actual/up" "$fixture/actual/deep/item"
ln -s actual/deep "$fixture/alias"
ln -s "$fixture/alias" "$fixture/absolute"
ln -s /actual/deep "$fixture/sysroot-absolute"
ln -s ../../.. "$fixture/sysroot-parent"
ln -s .. "$fixture/actual/deep/back"
ln -s missing "$fixture/broken"
ln -s cycle "$fixture/cycle"
i=0
while [ "$i" -lt 40 ]; do
 next=$((i + 1)); target="chain$next"
 if [ "$i" = 39 ]; then target=file; fi
 ln -s "$target" "$fixture/chain$i"
 i=$next
done
ln -s chain0 "$fixture/too-many"
for length in 256 600; do
 target=$(printf "%${length}s" '' | tr ' ' x)
 ln -s "$target" "$fixture/long$length"
done
export MEH_CACHE_DIR="$tmp/cache" CC="$tmp/no-cc" CXX="$tmp/no-cxx"
for backend in '' llvm; do
 MEH_BACKEND="$backend" "$compiler" build "$root/tests/toolchain/symlink_paths/main.meh" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib -o "$tmp/probe" > "$tmp/build.log" 2>&1 || { cat "$tmp/build.log" >&2; exit 1; }
 MEH_LEAK=1 "$tmp/probe" "$fixture" "$physical" > "$tmp/run.log" 2>&1 || { cat "$tmp/run.log" >&2; exit 1; }
 grep -q '^meh leak report: 0 object(s) never freed' "$tmp/run.log"
 cat "$tmp/run.log"
done
