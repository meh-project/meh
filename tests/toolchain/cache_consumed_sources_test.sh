#!/bin/sh
set -eu
compiler=${1:?usage: cache_consumed_sources_test.sh COMPILER FROZEN_STDLIB [native|llvm]}
stdlib=${2:?frozen standard library required}
backend=${3:-native}
case "$backend" in native) export MEH_BACKEND= ;; llvm) compiler=${MEH_TEST_LLVM_COMPILER:?set MEH_TEST_LLVM_COMPILER to the historical compiler}; export MEH_BACKEND=llvm ;; *) printf 'unsupported backend: %s\n' "$backend" >&2; exit 2 ;; esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
tmp=$(mktemp -d /tmp/meh-cache-consumed.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Consumed source artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/source" "$tmp/tools with spaces"
printf 'fn main() int64 { ret 17 }\n' > "$tmp/source/main.meh"
printf 'fn main() int64 { ret 23 }\n' > "$tmp/next.meh"
cat > "$tmp/tools with spaces/compatible linker" <<'SH'
#!/bin/sh
set -eu
printf 'link\n' >> "$MEH_AUDIT_ROOT/links"
if [ -f "$MEH_AUDIT_ROOT/fail" ]; then printf 'injected linker failure\n' >&2; exit 1; fi
/usr/bin/ld "$@"
# Change the logical input after this invocation has consumed it.
cp "$MEH_AUDIT_ROOT/next.meh" "$MEH_AUDIT_ROOT/source/main.meh"
SH
chmod +x "$tmp/tools with spaces/compatible linker"
find "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" >> "$tmp/frozen.sha256"
limit=$(command -v gtimeout || command -v timeout)
export MEH_CACHE_DIR="$tmp/cache" MEH_AUDIT_ROOT="$tmp"
unset MEH_LEAK MEH_MEMORY_STATS MEH_CORO_STATS MEH_PROFILE_OUTPUT MEH_CORO_TRACE_OUTPUT
build() { "$limit" -k 5 90 "$compiler" build "$tmp/source" --stdlib "$stdlib" --runtime none --static-runtime --static-stdlib --linker "$tmp/tools with spaces/compatible linker" -o "$tmp/program" "$@"; }
expect_exit() { actual=0; "$tmp/program" || actual=$?; [ "$actual" = "$1" ]; }
build --force > "$tmp/first.log" 2>&1 || { cat "$tmp/first.log" >&2; exit 1; }
expect_exit 17
build > "$tmp/changed.log" 2>&1 || { cat "$tmp/changed.log" >&2; exit 1; }
expect_exit 23
[ "$(wc -l < "$tmp/links" | tr -d ' ')" = 2 ]
build > "$tmp/warm.log" 2>&1 || { cat "$tmp/warm.log" >&2; exit 1; }
grep -Fq "BUILD $tmp/program: up to date (cached)" "$tmp/warm.log"
[ "$(wc -l < "$tmp/links" | tr -d ' ')" = 2 ]
find "$tmp/cache" -name '*.entry' -type f -exec shasum -a 256 {} + > "$tmp/entries.sha256"
shasum -a 256 "$tmp/program" > "$tmp/program.sha256"
touch "$tmp/fail"
if build --force > "$tmp/failed.log" 2>&1; then cat "$tmp/failed.log" >&2; exit 1; fi
grep -Fq 'injected linker failure' "$tmp/failed.log"
shasum -a 256 -c "$tmp/entries.sha256" > "$tmp/entries.verify.log"
shasum -a 256 -c "$tmp/program.sha256" > "$tmp/program.verify.log"
rm "$tmp/fail"
build > "$tmp/recovered.log" 2>&1 || { cat "$tmp/recovered.log" >&2; exit 1; }
grep -Fq "BUILD $tmp/program: up to date (cached)" "$tmp/recovered.log"
[ "$(wc -l < "$tmp/links" | tr -d ' ')" = 3 ]
expect_exit 23
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
printf 'ok consumed source cache identity, warm reuse and failed-link preservation\n'
