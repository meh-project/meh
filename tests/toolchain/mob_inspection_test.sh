#!/bin/sh
# Exercise the installed CLI with small, known file layouts.
set -eu
mob=${1:?usage: mob_inspection_test.sh /path/to/mob}
dir=$(mktemp -d "${TMPDIR:-/tmp}/mob-inspect.XXXXXX")
trap 'rm -rf "$dir"' EXIT
node - "$dir" <<'JS'
const fs = require('fs')
const dir = process.argv[2]
const write = (name, bytes) => fs.writeFileSync(dir + '/' + name, bytes)
const pe = Buffer.alloc(464)
pe.write('MZ')
pe.writeUInt32LE(64,60)
pe.write('PE',64)
pe.writeUInt16LE(0x8664,68)
pe.writeUInt16LE(1,70)
pe.writeUInt16LE(240,84)
pe.writeUInt16LE(0x2002,86)
pe.writeUInt16LE(0x20b,88)
pe.writeUInt32LE(32,124)
pe.write('.text',328)
pe.writeUInt32LE(96,336)
pe.writeUInt32LE(4096,340)
pe.writeUInt32LE(32,344)
pe.writeUInt32LE(416,348)
pe.writeUInt32LE(0x60000020,364)
// End the headers after the whole section table.
pe.writeUInt32LE(369,148)
write('sample.dll',pe)
const wasm = Buffer.from('0061736d0100000001040160000003020100070501017800000a040102000b','hex')
write('sample.wasm',wasm)
write('invalid',wasm.subarray(0,wasm.length-1))
const h = ['entry.wasm/'.padEnd(16),'0'.padEnd(12),'0'.padEnd(6),'0'.padEnd(6),'644'.padEnd(8),String(wasm.length).padEnd(10),'\x60\n'].join('')
write('sample.a',Buffer.concat([Buffer.from('!<arch>\n'+h),wasm,Buffer.from('\n')]))
JS
for sample in sample.dll sample.wasm sample.a; do
	"$mob" --json "$dir/$sample" > "$dir/$sample.json"
done
"$mob" "$dir/sample.wasm" | grep -F 'functions[0].fileOffset = 29' >/dev/null
if "$mob" --json "$dir/invalid" > "$dir/failed" 2>/dev/null; then exit 1; fi
test ! -s "$dir/failed"
node - "$dir" <<'JS'
const assert = require('assert').strict
const read = name => JSON.parse(require('fs').readFileSync(process.argv[2]+'/'+name+'.json'))
const pe = read('sample.dll')
assert.equal(pe.schema,'mob/v1')
assert.equal(pe.dll,true)
assert.equal(pe.symbols.length,0)
assert.equal(pe.sections[0].memoryBytes,96)
assert.equal(pe.sections[0].fileBytes,32)
assert.deepEqual(pe.fileGaps.map(g=>[g.kind,g.fileOffset,g.fileBytes]),[
    ['alignment',369,15], ['unattributed',384,32], ['unattributed',448,16]
])
const wasm = read('sample.wasm')
assert.equal(wasm.exports[0].index,wasm.functions[0].index)
assert.equal(wasm.functions[0].fileBytes,2)
const member = read('sample.a').members[0]
assert.equal(member.name,'entry.wasm')
assert.deepEqual(member.image,wasm)
JS
