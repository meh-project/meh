#!/bin/sh
set -eu
compiler=${1:?usage: cache_static_dependency_test.sh COMPILER FROZEN_STDLIB [native|llvm]}
stdlib=${2:?frozen standard library required}
backend=${3:-native}
case "$backend" in native) selection=; linker=mld ;; llvm) selection=llvm; linker=/usr/bin/ld ;; *) exit 2 ;; esac
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
tmp=$(mktemp -d /tmp/meh-static-dependency-cache.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Static dependency cache artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/source"
cat > "$tmp/source/main.meh" <<'MEH'
@mod cache_dependency
class Holder
{
 value:string
 fn init(value:string) { self.value = value }
}
fn Make(value:string) Holder { ret new Holder(value) }
MEH
output="$tmp/libdependency.lib"
header="$tmp/dependency.h"
find "$tmp/source" "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" >> "$tmp/frozen.sha256"
limit=$(command -v gtimeout || command -v timeout)
export MEH_CACHE_DIR="$tmp/cache"
unset MEH_LEAK MEH_MEMORY_STATS MEH_CORO_STATS MEH_PROFILE_OUTPUT MEH_CORO_TRACE_OUTPUT
build() {
 MEH_BACKEND="$selection" "$limit" -k 5 90 "$compiler" build "$tmp/source" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --linker "$linker" -o "$output" "$@"
}
build --force > "$tmp/cold.log" 2>&1 || { cat "$tmp/cold.log" >&2; exit 1; }
/usr/bin/ar -t "$output" > "$tmp/members"
grep -Eq '^runtime-[0-9]+\.o$' "$tmp/members"
shasum -a 256 "$output" "$header" > "$tmp/output.sha256"
find "$tmp/cache" -type f -name '*.entry' -exec shasum -a 256 {} + > "$tmp/records.sha256"
find "$tmp/cache" -type f -name '*.entry' -exec stat -f '%N:%i:%m:%c:%z' {} + | sort > "$tmp/record-stat"
for state in warm restored; do
 if [ "$state" = restored ]; then rm "$output" "$header"; fi
 build > "$tmp/$state.log" 2>&1 || { cat "$tmp/$state.log" >&2; exit 1; }
 grep -Fq "BUILD $output: up to date (cached)" "$tmp/$state.log"
 shasum -a 256 -c "$tmp/output.sha256" > "$tmp/$state.verify.log"
 shasum -a 256 -c "$tmp/records.sha256" > "$tmp/$state.records.log"
 find "$tmp/cache" -type f -name '*.entry' -exec stat -f '%N:%i:%m:%c:%z' {} + | sort > "$tmp/record-stat-after"
 cmp "$tmp/record-stat" "$tmp/record-stat-after"
done
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
printf 'ok %s static runtime dependency identity, warm reuse and archive/header restoration\n' "$backend"
