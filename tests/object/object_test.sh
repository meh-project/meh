#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
MEH=${MEH:-${1:-$ROOT/mehc/mehc}}
cc=${CC:-clang}
WORK=$(mktemp -d /tmp/meh-object-test.XXXXXX)
trap 'rm -rf "$WORK"' EXIT HUP INT TERM
command -v taskpolicy >/dev/null 2>&1 || { echo 'object tests: taskpolicy is required' >&2; exit 1; }
mkdir -p "$WORK/sources"
for source in verify malformed loop_scope; do
	cp "$ROOT/tests/object/$source.meh" "$WORK/sources/$source.meh"
done
export MEH_CACHE_DIR="$WORK/cache"
run_test()
{
	CC=/missing/object-test-cc CXX=/missing/object-test-cxx \
		taskpolicy -m 4096 "$MEH" test "$WORK/sources/$1.meh" \
		--stdlib "$ROOT/stdlib" --static-runtime --static-stdlib --workers 1 --timeout 30
}
for target in x86_64-linux-gnu aarch64-linux-gnu i386-linux-gnu x86_64-apple-darwin arm64-apple-darwin i386-apple-darwin x86_64-windows-msvc aarch64-windows-msvc i686-windows-msvc
do
	"$cc" --target="$target" -fno-common -c "$ROOT/tests/object/fixture.c" -o "$WORK/$target.o"
	MEH_OBJECT_FIXTURE="$WORK/$target.o" run_test verify
done

run_test malformed
run_test loop_scope
