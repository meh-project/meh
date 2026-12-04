#!/bin/sh
set -eu
compiler=${1:?usage: descriptor_snapshot_test.sh COMPILER FROZEN_STDLIB}
stdlib=${2:?frozen standard library with descriptor metadata required}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d /tmp/meh-descriptor-snapshot.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$tmp"; else printf 'Descriptor snapshot artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/unit" "$tmp/data"
cp "$root/tests/toolchain/fixtures/descriptor_snapshot/"*.meh "$tmp/unit/"
ruby - "$root" "$tmp/unit" <<'RUBY'
root, unit = ARGV
body = File.read(root + '/stdlib/os/snapshot.meh').sub('@mod os', '@mod descriptorproof')
body = body.gsub(/\bFileInfo\b/, 'os.FileInfo').gsub('os.ReadfileBytesInfo(', 'proofReadfileBytesInfo(').gsub('osSameFileSnapshot(', 'proofSameFileSnapshot(')
body = body.gsub(/\bFile\b/, 'SnapshotFile').gsub('io.DefaultReadAllLimit', 'snapshotReadLimit()')
body = body.gsub('os.OpenFile(', 'snapshotOpen(').gsub('io.ReadAllBytes(', 'snapshotReadAll(')
File.write(unit + '/snapshot.meh', body)
[['mehc/compiler/source_inputs.meh', 'compiler'], ['stdlib/link/macholink/darwin_input_files.meh', 'macholink']].each do |file, mod|
 body = File.read(root + '/' + file).sub('@mod ' + mod, '@mod descriptorproof').gsub('os.ReadfileBytesInfo(', 'boundReadfileBytesInfo(')
 File.write(unit + '/' + File.basename(file), body)
end
RUBY
find "$tmp/unit" "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" >> "$tmp/frozen.sha256"
limit=$(command -v gtimeout || command -v timeout)
unset MEH_LEAK MEH_MEMORY_STATS MEH_CORO_STATS MEH_PROFILE_OUTPUT MEH_CORO_TRACE_OUTPUT
MEH_BACKEND="${MEH_BACKEND:-}" MEH_CACHE_DIR="$tmp/cache" "$limit" -k 5 90 "$compiler" build "$tmp/unit" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --linker mld -o "$tmp/check" > "$tmp/build.log" 2>&1 || { cat "$tmp/build.log" >&2; exit 1; }
MEH_LEAK=1 "$limit" -k 2 20 "$tmp/check" "$tmp/data" > "$tmp/run.log" 2>&1 || { cat "$tmp/run.log" >&2; exit 1; }
cat "$tmp/run.log"
grep -Eq '^ok descriptor snapshots \([0-9]+ checks\)$' "$tmp/run.log"
grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/run.log"
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
