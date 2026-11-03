#!/bin/sh
set -eu
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
compiler=${1:?usage: runtime_partial_cache_test.sh COMPILER STDLIB}
stdlib=${2:?usage: runtime_partial_cache_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
timeout=$(command -v gtimeout || command -v timeout)
tmp=$(mktemp -d /tmp/meh-runtime-partial-cache.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Runtime cache artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
export MEH_CACHE_DIR="$tmp/cache"
unset MEH_BACKEND MEH_LEAK MEH_MEMORY_STATS MEH_CORO_STATS MEH_PROFILE_OUTPUT MEH_CORO_TRACE_OUTPUT
printf 'fn main() { println("runtime cache recovered") }\n' > "$tmp/main.meh"
shasum -a 256 "$compiler" "$tmp/main.meh" > "$tmp/frozen.sha256"
find "$stdlib" -type f -exec shasum -a 256 {} + >> "$tmp/frozen.sha256"
build()
{
	"$timeout" -k 5 90 "$compiler" build "$tmp/main.meh" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --linker mld --force --verbose -o "$tmp/program" > "$tmp/$1.log" 2>&1 || { cat "$tmp/$1.log" >&2; exit 1; }
}
build cold
find "$tmp/cache/build" -type f -name libmeh_runtime.entry > "$tmp/records"
[ "$(wc -l < "$tmp/records" | tr -d ' ')" = 1 ]
record=$(cat "$tmp/records")
find "$tmp/cache/runtime-static" -type f -name libmeh_runtime.a > "$tmp/archives"
[ "$(wc -l < "$tmp/archives" | tr -d ' ')" = 1 ]
archive=$(cat "$tmp/archives")
shasum -a 256 "$archive" > "$tmp/archive.sha256"
build warm
grep -F 'libmeh_runtime.a: up to date (cached)' "$tmp/warm.log" > /dev/null
shasum -a 256 -c "$tmp/archive.sha256" > /dev/null
# Evict only the record. The existing compiler-owned output must be rebuilt,
# while ordinary user-owned output overwrite protection remains in force.
rm "$record"
build recovered
[ -s "$record" ]
"$timeout" -k 2 10 "$tmp/program" > "$tmp/stdout"
printf 'runtime cache recovered\n' > "$tmp/expected"
cmp "$tmp/expected" "$tmp/stdout"
build warm-recovered
grep -F 'libmeh_runtime.a: up to date (cached)' "$tmp/warm-recovered.log" > /dev/null
printf 'foreign output\n' > "$tmp/foreign"
cp "$tmp/foreign" "$tmp/foreign.expected"
if "$timeout" -k 5 90 "$compiler" build "$tmp/main.meh" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --linker mld -o "$tmp/foreign" > "$tmp/foreign.log" 2>&1; then
	printf 'foreign output overwritten without --force\n' >&2
	exit 1
fi
grep -F 'already exists (use --force to overwrite)' "$tmp/foreign.log" > /dev/null
cmp "$tmp/foreign.expected" "$tmp/foreign"
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
printf 'Partial runtime cache recovery and warm reuse passed\n'
