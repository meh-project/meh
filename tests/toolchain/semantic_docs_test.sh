#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
MEHC=${1:?usage: semantic_docs_test.sh COMPILER MEHDOC}
export MEHC
doc=${2:?missing mehdoc}
fixture=$root/tests/toolchain/fixtures/semantic-docs
tmp=$(mktemp -d "${TMPDIR:-/tmp/meh-build}/semantic-docs.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
for format in json html markdown; do
	"$doc" --stdlib "$root/stdlib" --format "$format" "$fixture" > "$tmp/$format"
done
"$MEHC" docs "$root/tests/docs/sample.meh" > "$tmp/playground"
cmp "$root/tests/docs/sample.json" "$tmp/playground"
if "$doc" --format invalid "$fixture" > "$tmp/bad" 2>/dev/null; then exit 1; fi
test ! -s "$tmp/bad"
node - "$tmp" <<'JS'
const assert = require('assert').strict
const read = f => require('fs').readFileSync(process.argv[2]+'/'+f,'utf8')
const model = JSON.parse(read('json')), md = read('markdown'), html = read('html')
assert.equal(model.schema,'mehdoc/v1')
assert.deepEqual(model.modules.map(m=>m.name),['docsapp','left','right'])
const rows = new Map(model.modules.flatMap(m=>m.declarations).map(d=>[d.id,d]))
for (const d of rows.values()) {
    assert.ok(d.line > 0 && d.source.endsWith('.meh'))
    assert.ok(html.includes('<code>'+d.signature+'</code>'))
    assert.ok(md.includes('`'+d.signature+'`'))
    for (const r of d.relationships) {
        assert.ok(rows.has(r.target))
        assert.ok(html.includes('href="#'+r.target+'"'))
        assert.ok(md.includes('](#'+r.target+')'))
    }
}
const refs = id => rows.get(id).relationships.map(r=>[r.relation,r.target])
assert.deepEqual(refs('left.Read'),[['type','left.Widget']])
assert.deepEqual(refs('right.Read'),[['type','right.Widget']])
assert.deepEqual(refs('docsapp.Inspect'),[['type','left.Widget'],['type','right.Widget'],['example','left.Read'],['example','right.Read']])
assert.deepEqual(refs('docsapp.HasName'),[['requires','docsapp.Named']])
assert.deepEqual(refs('docsapp.Label'),[['constraint','docsapp.HasName']])
JS
