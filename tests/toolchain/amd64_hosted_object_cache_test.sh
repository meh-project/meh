#!/bin/sh
set -eu
compiler=${1:?usage: amd64_hosted_object_cache_test.sh COMPILER STDLIB [FREEBSD_SYSROOT]}
stdlib=${2:?standard library required}
sysroot=${3:-}
tmp=$(mktemp -d "${TMPDIR:-/tmp/meh-build}/meh-amd64-object-cache.XXXXXX")
cleanup()
{
	result=$?
	if [ "$result" = 0 ]; then rm -rf "$tmp"
	else printf 'AMD64 object cache artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
export MEH_CACHE_DIR="$tmp/cache" MEH_AMD64_CALLABLE_ABI=checked MEH_BACKEND=amd64-native MEH_TRACE_PHASES=1
unset MEH_CACHE_COMPILER_EPOCH MEH_BACKEND_OBJECT_ONLY
printf 'fn main() int64 { ret 17 }\n' > "$tmp/main.meh"

if [ -n "$sysroot" ]; then
	set -- -T freebsd/amd64 --sysroot "$sysroot" --linker ld.lld
	switch=--static
elif [ "$(uname -s)" = Darwin ]; then
	set -- -T darwin/amd64 --linker mld
	switch=--strip=always
else
	set -- -T linux/amd64 --linker mld
	switch=--static
fi

build()
{
	step=$1
	shift
	mkdir "$tmp/$step"
	"$compiler" build "$tmp/main.meh" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib \
		--emit-asm -v -o "$tmp/$step/probe" "$@" > "$tmp/$step.log" 2>&1 ||
		{ cat "$tmp/$step.log" >&2; exit 1; }
}

build cold "$@" --strip=never
build relink "$@" "$switch"
grep -F 'amd64-object-cache-hit' "$tmp/relink.log" | grep -Fq "$tmp/relink/probe"
if grep -F 'amd64-lower' "$tmp/relink.log" | grep -Fq "$tmp/relink/probe"; then exit 1; fi
grep -Fq 'libmeh_runtime.a: up to date (cached)' "$tmp/relink.log"
cmp "$tmp/cold/probe.s" "$tmp/relink/probe.s"
if cmp -s "$tmp/cold/probe" "$tmp/relink/probe"; then exit 1; fi
if [ "$switch" = --static ]; then
	file "$tmp/cold/probe" | grep -q 'dynamically linked'
	file "$tmp/relink/probe" | grep -q 'statically linked'
else
	result=0
	"$tmp/relink/probe" || result=$?
	test "$result" -eq 17
fi

printf 'fn main() int64 { ret 19 }\n' > "$tmp/main.meh"
build changed "$@" "$switch"
if grep -Fq 'amd64-object-cache-hit' "$tmp/changed.log"; then exit 1; fi
if cmp -s "$tmp/changed/probe.s" "$tmp/relink/probe.s"; then exit 1; fi

record=$(find "$MEH_CACHE_DIR" -path '*/objects/*.entry' -type f)
printf 'truncated\n' > "$record"
build damaged "$@" "$switch"
if grep -Fq 'amd64-object-cache-hit' "$tmp/damaged.log"; then exit 1; fi
cmp "$tmp/changed/probe.s" "$tmp/damaged/probe.s"
build restored "$@" "$switch"
grep -Fq 'amd64-object-cache-hit' "$tmp/restored.log"
if [ "$switch" != --static ]; then
	result=0
	"$tmp/restored/probe" || result=$?
	test "$result" -eq 19
fi
printf 'AMD64 relinks cached objects and rebuilds invalid or changed inputs\n'
