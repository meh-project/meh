#!/bin/sh
set -eu
ulimit -c 0
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: filesystem_policy_test.sh COMPILER FROZEN_STDLIB [CACHE_DIR]}
stdlib=${2:?usage: filesystem_policy_test.sh COMPILER FROZEN_STDLIB [CACHE_DIR]}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
case "$(uname -s):$(uname -m)" in Darwin:arm64) ;; *) echo 'Filesystem policy: requires Darwin/arm64 for actual long-name fixture'; exit 0 ;; esac
timeout=$(command -v gtimeout || command -v timeout)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-filesystem-policy.XXXXXX")
cache=${3:-"$tmp/cache"}
cleanup() { status=$?; if [ "$status" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$tmp"; else printf 'Filesystem policy artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/unit" "$tmp/files" "$tmp/files/directory" "$tmp/target" "$tmp/target/nest"
printf abcde > "$tmp/files/plain"
ln -s "$tmp/target/nest" "$tmp/files/link"
ruby - "$tmp/files" <<'RUBY'
root = ARGV.fetch(0)
[128,150].each { |count| File.write("#{root}/#{'é' * count}", 'fixture') }
RUBY
fixtures="$root/tests/toolchain/fixtures/filesystem_policy"
cp "$fixtures/main.meh" "$fixtures/directory.meh" "$fixtures/metadata_records.meh" "$tmp/unit/"
cp "$root/tests/io/progress.meh" "$tmp/unit/progress.meh"
ruby "$fixtures/extract.rb" "$stdlib" "$tmp/unit" "$tmp"
find "$tmp/unit" -name '*.meh' -exec shasum -a 256 {} \; > "$tmp/source.sha256"
for backend in ${MEH_FILESYSTEM_BACKENDS:-native llvm}; do
 selection=; linker=--linker=mld
 if [ "$backend" = llvm ]; then selection=llvm; linker=; fi
 if ! env -u MEH_LEAK MEH_BACKEND="$selection" MEH_CACHE_DIR="$cache" "$timeout" -k 5 180 "$compiler" build "$tmp/unit" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib $linker --force -o "$tmp/test" > "$tmp/build.log" 2>&1; then cat "$tmp/build.log" >&2; exit 1; fi
 if ! MEH_LEAK=1 "$timeout" -k 2 15 "$tmp/test" > "$tmp/run.log" 2>&1; then cat "$tmp/run.log" >&2; exit 1; fi
 grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/run.log"
 grep -E '^ok filesystem policy \([0-9]+ checks\)$' "$tmp/run.log"
 tail -1 "$tmp/run.log"
 shasum -a 256 -c "$tmp/source.sha256" > /dev/null
 rm "$tmp/test"
 printf 'Filesystem policy: %s passed\n' "$backend"
done
