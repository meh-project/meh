#!/bin/sh
set -eu
compiler=${1:?usage: cache_publication_test.sh COMPILER FROZEN_STDLIB [native|llvm]}
stdlib=${2:?frozen standard library required}
backend=${3:-native}
case "$backend" in native) selection=; linker=mld ;; llvm) selection=llvm; linker=/usr/bin/ld ;; *) exit 2 ;; esac
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
tmp=$(mktemp -d /tmp/meh-cache-publication.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Cache publication artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
find "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" >> "$tmp/frozen.sha256"
printf 'cache path is deliberately a file\n' > "$tmp/unavailable-cache"
shasum -a 256 "$tmp/unavailable-cache" > "$tmp/cache-path.sha256"
export MEH_CACHE_DIR="$tmp/unavailable-cache"
mkdir "$tmp/scratch"
export TMPDIR="$tmp/scratch/"
unset MEH_LEAK MEH_MEMORY_STATS MEH_CORO_STATS MEH_PROFILE_OUTPUT MEH_CORO_TRACE_OUTPUT
limit=$(command -v gtimeout || command -v timeout)
for value in 17 23; do
 printf 'fn main() int64 { ret %s }\n' "$value" > "$tmp/main.meh"
 MEH_BACKEND="$selection" "$limit" -k 5 90 "$compiler" build "$tmp/main.meh" --stdlib "$stdlib" --runtime none --shared-runtime embedded --static-stdlib --linker "$linker" -o "$tmp/program" --force > "$tmp/$value.log" 2>&1 || { cat "$tmp/$value.log" >&2; exit 1; }
 grep -Fq "warning: could not create build cache directory '" "$tmp/$value.log"
 actual=0; "$limit" -k 2 10 "$tmp/program" || actual=$?
 [ "$actual" = "$value" ]
 shasum -a 256 -c "$tmp/cache-path.sha256" > "$tmp/cache-path.verify.log"
 [ -z "$(ls -A "$tmp/scratch")" ]
done
mkdir "$tmp/library"
cat > "$tmp/library/main.meh" <<'MEH'
@mod cache_unavailable
class Holder { value:int64; fn init(value:int64) { self.value = value } }
fn Make(value:int64) Holder { ret new Holder(value) }
MEH
MEH_BACKEND="$selection" "$limit" -k 5 90 "$compiler" build "$tmp/library" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --linker "$linker" -o "$tmp/libunavailable.lib" --force > "$tmp/library.log" 2>&1 || { cat "$tmp/library.log" >&2; exit 1; }
/usr/bin/ar -t "$tmp/libunavailable.lib" > "$tmp/members"
grep -Eq '^runtime-[0-9]+\.o$' "$tmp/members"
[ -s "$tmp/unavailable.h" ]
[ -z "$(ls -A "$tmp/scratch")" ]
shasum -a 256 -c "$tmp/cache-path.sha256" > "$tmp/library.cache-path.verify.log"
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
printf 'ok %s non-fatal cache publication, executable replacement and owned runtime archive cleanup\n' "$backend"
