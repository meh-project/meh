#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: mld_image_writer_test.sh COMPILER FROZEN_STDLIB}
stdlib=${2:?frozen standard library required}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
tmp=$(mktemp -d /tmp/meh-mld-image-writer.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'MLD image writer artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/unit"
cp "$root/tests/toolchain/fixtures/mld_image_writer/main.meh" "$tmp/unit/main.meh"
ruby - "$root" "$tmp/unit/main.meh" <<'RUBY'
root, output = ARGV
body = File.read(root + '/tools/mld/darwin_output.meh')
raise 'expected one production writer opener' unless body.scan('os.OpenFile(').size == 1
body = body.sub('@mod mld', '').sub('@inc os', '').sub('os.OpenFile(', 'writerOpen(')
File.open(output, 'a') { |file| file.write(body) }
RUBY
MEH_LEAK=1 MEH_BACKEND="${MEH_BACKEND:-}" MEH_CACHE_DIR="$tmp/cache" "$compiler" test "$tmp/unit/main.meh" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --workers 1 --timeout 30 > "$tmp/run.log" 2>&1 || { cat "$tmp/run.log" >&2; exit 1; }
cat "$tmp/run.log"
grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/run.log"
