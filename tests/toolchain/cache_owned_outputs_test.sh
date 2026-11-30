#!/bin/sh
set -eu
compiler=${1:?usage: cache_owned_outputs_test.sh COMPILER STDLIB}
stdlib=${2:?standard library required}
case "$compiler" in /*) ;; *) compiler=$PWD/$compiler ;; esac
case "$stdlib" in /*) ;; *) stdlib=$PWD/$stdlib ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
work=$(mktemp -d "${TMPDIR:-/tmp/meh-build}/meh-cache-owned.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$work"; else printf 'Owned cache artefacts: %s\n' "$work" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
export MEH_CACHE_DIR=$work/cache
unset MEH_BACKEND
cd "$work"
printf 'fn main() int64 { ret 17 }\n' >main.meh
build() {
	"$compiler" build main.meh --stdlib "$stdlib" --runtime none --emit-asm -o app "$@" >stdout 2>stderr
}
build
cp app first
cp app.s first.s
build
cmp first app
cmp first.s app.s
rm app app.s
build
cmp first app
cmp first.s app.s
printf 'foreign primary\n' >foreign
cp foreign app
if build; then exit 1; fi
cmp foreign app
cmp first.s app.s
cp first app
rm app.s
mkdir app.s
if build --force; then exit 1; fi
cmp first app
test -d app.s
rmdir app.s
ln -s foreign app.s
if build --force; then exit 1; fi
cmp first app
test -L app.s
printf 'foreign primary\n' | cmp - foreign
printf 'Owned cache publication preserved unrelated files and prior generations\n'
