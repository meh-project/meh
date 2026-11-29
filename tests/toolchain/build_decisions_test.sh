#!/bin/sh
set -eu
compiler=${1:?usage: build_decisions_test.sh COMPILER MEHDEP}
explorer=${2:?missing mehdep}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp/meh-build}/build-record.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
export MEH_CACHE_DIR="$tmp/cache"
mkdir -p "$tmp/src/lib"
cat > "$tmp/src/main.meh" <<'MEH'
@inc ./lib
fn Wrap(value:int64) int64 { ret helper.Twice(value) }
fn main() int64 { ret Wrap(1) }
MEH
cat > "$tmp/src/lib/lib.meh" <<'MEH'
@mod helper
fn Twice[T:numeric](x:T) T { ret x + x }
MEH
build() { "$compiler" build "$tmp/src/main.meh" --stdlib "$root/stdlib" --static --cache-compiler-epoch test-record -o "$tmp/app" --record "$tmp/$1"; }
build cold
build warm
printf '\n// Change the dependency snapshot.\n' >> "$tmp/src/lib/lib.meh"
build changed
"$explorer" --why Wrap --unit "$tmp/src/main.meh" "$tmp/cold" > "$tmp/why"
grep -Fq 'main -> Wrap' "$tmp/why"
for format in dot svg json; do "$explorer" --format "$format" "$tmp/cold" > "$tmp/$format"; done
grep -q 'digraph build' "$tmp/dot"
grep -q '<svg ' "$tmp/svg"
node - "$tmp" <<'JS'
const fs = require('fs'), assert = require('assert').strict
const dir = process.argv[2], unit = dir+'/src/main.meh'
const read = name => JSON.parse(fs.readFileSync(dir+'/'+name))
const events = name => read(name).events.filter(e=>e.unit===unit)
const cold = events('cold'), warm = events('warm'), changed = events('changed')
assert.equal(read('json').schema,'mehdep/v1')
assert.equal(read('cold').status,0)
assert.ok(cold.some(e=>e.kind==='compile'))
assert.ok(cold.some(e=>e.kind==='phase' && Number(e.detail)>=0))
assert.ok(cold.some(e=>e.kind==='include' && e.to.endsWith('/lib/lib.meh')))
assert.ok(cold.some(e=>e.kind==='instantiate' && e.to.includes('Twice')))
assert.ok(warm.some(e=>e.kind==='reuse' && e.to===dir+'/app' && e.detail==='test-record'))
assert.ok(changed.some(e=>e.kind==='cache-reject'))
const digest = events => events.find(e=>e.kind==='source' && e.to.endsWith('/lib/lib.meh')).detail
assert.equal(digest(cold),digest(warm))
assert.notEqual(digest(cold),digest(changed))
JS
