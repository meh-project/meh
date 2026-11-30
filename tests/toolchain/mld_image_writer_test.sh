#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: mld_image_writer_test.sh COMPILER STDLIB [MLD]}
stdlib=${2:?standard library required}
case "$compiler" in /*) ;; *) compiler=$PWD/$compiler ;; esac
case "$stdlib" in /*) ;; *) stdlib=$PWD/$stdlib ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
tmp=$(mktemp -d "${TMPDIR:-/tmp/meh-build}/meh-mld-image-writer.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'MLD image writer artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mld=${3:-"$tmp/mld"}
case "$mld" in /*) ;; *) mld=$PWD/$mld ;; esac
export MEH_CACHE_DIR=$tmp/cache
if [ "$#" -lt 3 ]; then
	"$compiler" build "$root/tools/mld" --stdlib "$stdlib" --static-runtime --static-stdlib -o "$mld"
fi
cd "$tmp"
"$mld" --help | grep -Fq 'macho|pe|pooka'
"$mld" help pe | grep -Fq -- '--subsystem'
"$mld" help pooka | grep -Fq -- '--build-id'
"$mld" help macho | grep -Fq -- '-syslibroot'
printf 'int main(void) { return 17; }\n' >main.c
/usr/bin/clang -mmacosx-version-min=15.0 -c main.c -o main.o
sdk=$(/usr/bin/xcrun --sdk macosx --show-sdk-path)
link() { "$mld" "$@" -arch arm64 -platform_version macos 15.0 15.0 -syslibroot "$sdk" -o app main.o -lSystem; }
printf 'unrelated bytes\n' >original
cp original app
if link macho; then exit 1; fi
cmp original app
link macho --force
test -x app
/usr/bin/codesign --verify --strict app
status=0
./app || status=$?
test "$status" = 17
cp app expected
link
cmp expected app
rm app
ln -s original app
if link macho --force; then exit 1; fi
test -L app
printf 'unrelated bytes\n' | cmp - original
printf 'Mach-O output safety and legacy driver compatibility passed\n'
