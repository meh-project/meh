#!/bin/sh
set -eu
compiler=${1:?usage: cache_compiler_epoch_test.sh COMPILER STDLIB}
stdlib=${2:?standard library required}
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
tmp=$(mktemp -d "${TMPDIR:-/tmp/meh-build}/meh-cache-epoch.XXXXXX")
cleanup()
{
	result=$?
	if [ "$result" = 0 ]; then rm -rf "$tmp"
	else printf 'Compiler cache artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
export MEH_CACHE_DIR="$tmp/cache"
unset MEH_BACKEND
cp "$compiler" "$tmp/first"
cp "$compiler" "$tmp/second"
/usr/bin/codesign --force --sign - --identifier test.cache.first "$tmp/first" >/dev/null 2>&1
/usr/bin/codesign --force --sign - --identifier test.cache.second "$tmp/second" >/dev/null 2>&1
if cmp -s "$tmp/first" "$tmp/second"; then exit 1; fi
printf 'fn main() int64 { ret 17 }\n' > "$tmp/main.meh"

build()
{
	producer=$1
	shift
	"$tmp/$producer" build "$tmp/main.meh" --stdlib "$stdlib" --runtime none --static-runtime --static-stdlib --linker mld -v -o "$tmp/probe" "$@" > "$tmp/build.log" 2>&1 ||
		{ cat "$tmp/build.log" >&2; exit 1; }
}

build first
build second
if grep -Fq "$tmp/probe: up to date (cached)" "$tmp/build.log"; then exit 1; fi
build first --cache-compiler-epoch compatible-generation
build second --cache-compiler-epoch compatible-generation
grep -Fq "$tmp/probe: up to date (cached)" "$tmp/build.log"
grep -Fq 'libmeh_runtime.a: up to date (cached)' "$tmp/build.log"
build second --cache-compiler-epoch=new-generation
if grep -Fq "$tmp/probe: up to date (cached)" "$tmp/build.log"; then exit 1; fi
printf 'fn main() int64 { ret 19 }\n' > "$tmp/main.meh"
build second --cache-compiler-epoch new-generation
if grep -Fq "$tmp/probe: up to date (cached)" "$tmp/build.log"; then exit 1; fi
result=0
"$tmp/probe" || result=$?
test "$result" -eq 19
echo 'Compiler epoch isolates compatible generations and invalidates source changes'
