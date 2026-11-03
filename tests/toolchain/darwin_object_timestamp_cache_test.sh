#!/bin/sh
set -eu
compiler=${1:?usage: darwin_object_timestamp_cache_test.sh COMPILER FROZEN_STDLIB}
stdlib=${2:?frozen standard library required}
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
tmp=$(mktemp -d /tmp/meh-object-timestamp-cache.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Object timestamp cache artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/source"
printf '.file 1 "timestamp.meh"\n.text\n.globl _fixtureValue\n_fixtureValue:\n.loc 1 1 0\n mov x0, #17\n ret\n' > "$tmp/value.s"
/usr/bin/as -arch arm64 -g -mmacosx-version-min=15.0 "$tmp/value.s" -o "$tmp/value.o"
touch -t 202001020304.05 "$tmp/value.o"
shasum -a 256 "$tmp/value.o" > "$tmp/object.sha256"
printf 'extern fn fixtureValue() int64\nfn main() int64 { ret fixtureValue() }\n' > "$tmp/source/main.meh"
cat > "$tmp/source/mehkfile" <<MEH
@inc mehk
fn targets()
{
 p = mehk.Project("local/object-timestamp")
 b = p.Binary("probe")
 b.Source("main.meh")
 b.LinkFlags("release", "$tmp/value.o")
 mehk.AddProject(p)
}
MEH
find "$tmp/source" "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" >> "$tmp/frozen.sha256"
limit=$(command -v gtimeout || command -v timeout)
export MEH_CACHE_DIR="$tmp/cache" MEH_BACKEND=
unset MEH_LEAK MEH_MEMORY_STATS MEH_CORO_STATS MEH_PROFILE_OUTPUT MEH_CORO_TRACE_OUTPUT
build() { "$limit" -k 5 45 "$compiler" build "$tmp/source" --stdlib "$stdlib" --runtime none --static-runtime --static-stdlib --linker=mld --strip never -o "$tmp/app" "$@"; }
check_timestamp() {
 expected=$(printf '%016x' "$(stat -f %m "$tmp/value.o")")
 /usr/bin/nm -ap "$tmp/app" > "$tmp/symbols"
 grep -Eq "^$expected .* OSO " "$tmp/symbols"
}
build --force > "$tmp/cold.log" 2>&1 || { cat "$tmp/cold.log" >&2; exit 1; }
check_timestamp
build > "$tmp/warm.log" 2>&1 || { cat "$tmp/warm.log" >&2; exit 1; }
grep -Fq "BUILD $tmp/app: up to date (cached)" "$tmp/warm.log"
touch -t 202101020304.05 "$tmp/value.o"
shasum -a 256 -c "$tmp/object.sha256" > "$tmp/object.verify.log"
build > "$tmp/changed.log" 2>&1 || { cat "$tmp/changed.log" >&2; exit 1; }
if grep -Fq "BUILD $tmp/app: up to date (cached)" "$tmp/changed.log"; then cat "$tmp/changed.log" >&2; printf 'timestamp-only object change incorrectly reused the cache\n' >&2; exit 1; fi
check_timestamp
actual=0; "$tmp/app" || actual=$?
[ "$actual" = 17 ]
build > "$tmp/recovered.log" 2>&1 || { cat "$tmp/recovered.log" >&2; exit 1; }
grep -Fq "BUILD $tmp/app: up to date (cached)" "$tmp/recovered.log"
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
printf 'ok explicit object timestamp identity, independent debug-map check and warm recovery\n'
