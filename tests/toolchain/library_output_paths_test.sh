#!/bin/sh
set -eu
compiler=${1:?usage: library_output_paths_test.sh COMPILER FROZEN_STDLIB [native|external]}
stdlib=${2:?frozen standard library required}
backend=${3:-native}
case "$backend" in native) linker=mld ;; external|llvm) linker=/usr/bin/ld ;; *) exit 2 ;; esac
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-library-output-paths.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$tmp"; else printf 'Library output path artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/source"
printf '@mod output_paths
fn Value() int64 { ret 17 }
' > "$tmp/source/main.meh"
export MEH_CACHE_DIR="$tmp/cache"
limit=$(command -v gtimeout || command -v timeout)
build() { output=$1; shift; "$limit" -k 5 90 "$compiler" build "$tmp/source" --stdlib "$stdlib" --runtime none --shared-runtime embedded --static-stdlib --linker "$linker" -o "$output" "$@"; }
for name in collision.h collision.H; do
 printf 'previous image\n' > "$tmp/$name"
 shasum -a 256 "$tmp/$name" > "$tmp/previous.sha256"
 if build "$tmp/$name" --force > "$tmp/collision.log" 2>&1; then cat "$tmp/collision.log" >&2; exit 1; fi
 grep -Fq 'library output conflicts with generated header' "$tmp/collision.log"
 shasum -a 256 -c "$tmp/previous.sha256" > "$tmp/previous.verify.log"
done
# A blocked header must preserve the previously published archive.
build "$tmp/libblocked.a" > "$tmp/blocked-first.log" 2>&1 || { cat "$tmp/blocked-first.log" >&2; exit 1; }
cp "$tmp/libblocked.a" "$tmp/previous.a"
rm "$tmp/blocked.h"
mkdir "$tmp/blocked.h"
printf '@mod output_paths
fn Value() int64 { ret 19 }
' > "$tmp/source/main.meh"
if build "$tmp/libblocked.a" --force > "$tmp/blocked.log" 2>&1; then cat "$tmp/blocked.log" >&2; exit 1; fi
cmp "$tmp/libblocked.a" "$tmp/previous.a"
# Cache hits and fresh links must both preserve a foreign header.
printf 'foreign header\n' > "$tmp/blocked.h.expected"
rmdir "$tmp/blocked.h"
cp "$tmp/blocked.h.expected" "$tmp/blocked.h"
for value in 17 19; do
 printf '@mod output_paths\nfn Value() int64 { ret %s }\n' "$value" > "$tmp/source/main.meh"
 if build "$tmp/libblocked.a" > "$tmp/blocked.log" 2>&1; then cat "$tmp/blocked.log" >&2; exit 1; fi
 grep -Fq 'already exists' "$tmp/blocked.log"
 cmp "$tmp/blocked.h.expected" "$tmp/blocked.h"
 cmp "$tmp/libblocked.a" "$tmp/previous.a"
done
build "$tmp/libblocked.a" --force > "$tmp/blocked.log" 2>&1 || { cat "$tmp/blocked.log" >&2; exit 1; }
build "$tmp/libblocked.a" > "$tmp/blocked.log" 2>&1 || { cat "$tmp/blocked.log" >&2; exit 1; }
# A distinct unconventional output remains allowed; its generated header has
# a different name and cannot clobber the archive.
build "$tmp/libdistinct.h" > "$tmp/distinct.log" 2>&1 || { cat "$tmp/distinct.log" >&2; exit 1; }
[ "$(head -c 7 "$tmp/libdistinct.h")" = '!<arch>' ]
[ -s "$tmp/distinct.h" ]
printf 'ok %s library output collisions, header failure cleanup and distinct explicit suffix\n' "$backend"
