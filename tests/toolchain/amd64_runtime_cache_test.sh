#!/bin/sh
set -eu
compiler=${1:?usage: amd64_runtime_cache_test.sh COMPILER STDLIB [FREEBSD_SYSROOT]}
stdlib=${2:?standard library required}
sysroot=${3:-}
tmp=$(mktemp -d "${TMPDIR:-/tmp/meh-build}/meh-amd64-runtime-cache.XXXXXX")
cleanup()
{
	result=$?
	if [ "$result" = 0 ]; then rm -rf "$tmp"
	else printf 'AMD64 runtime cache artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
export MEH_CACHE_DIR="$tmp/cache" MEH_AMD64_CALLABLE_ABI=checked MEH_BACKEND=amd64-native
unset MEH_CACHE_COMPILER_EPOCH MEH_BACKEND_OBJECT_ONLY
cp -R "$stdlib" "$tmp/stdlib"
printf 'fn main() int64 { ret 17 }\n' > "$tmp/main.meh"

if [ -n "$sysroot" ]; then
	set -- -T freebsd/amd64 --sysroot "$sysroot" --linker ld.lld
elif [ "$(uname -s)" = Darwin ]; then
	set -- -T darwin/amd64 --linker mld
else
	set -- -T linux/amd64 --linker mld
fi

build()
{
	"$compiler" build "$tmp/main.meh" --stdlib "$tmp/stdlib" --runtime full --static-runtime --static-stdlib \
		--force -v -o "$tmp/probe" "$@" > "$tmp/build.log" 2>&1 ||
		{ cat "$tmp/build.log" >&2; exit 1; }
}

build "$@"
record=$(find "$MEH_CACHE_DIR" -type f -name libmeh_runtime.entry)
test -s "$record"
archive=$(find "$MEH_CACHE_DIR"/runtime-static -type f -name libmeh_runtime.a)
test -s "$archive"
cp "$archive" "$tmp/expected.a"
rm "$archive" "$(dirname "$archive")/meh_runtime.h"
build "$@"
grep -Fq 'libmeh_runtime.a: up to date (cached)' "$tmp/build.log"
cmp "$archive" "$tmp/expected.a"
test -s "$(dirname "$archive")/meh_runtime.h"

printf '\nfn RuntimeCacheProbe() int64 { ret 38 }\n' >> "$tmp/stdlib/runtime/runtime.meh"
build "$@"
if grep -Fq 'libmeh_runtime.a: up to date (cached)' "$tmp/build.log"; then exit 1; fi
if cmp -s "$archive" "$tmp/expected.a"; then exit 1; fi
build "$@"
grep -Fq 'libmeh_runtime.a: up to date (cached)' "$tmp/build.log"
printf 'AMD64 static runtime restores its archive and header and rebuilds changed sources\n'
