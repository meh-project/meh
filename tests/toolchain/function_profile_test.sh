#!/bin/sh
set -eu
compiler=${1:?usage: function_profile_test.sh COMPILER MEHPROF}
report=${2:?missing mehprof}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp/meh-build}/function-profile.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
export MEH_CACHE_DIR="$tmp/cache"
src=$root/tests/toolchain/fixtures/function-profile/app.meh
"$compiler" build "$src" --stdlib "$root/stdlib" --static --profile-functions -o "$tmp/profile"
"$compiler" build "$src" --stdlib "$root/stdlib" --static -o "$tmp/plain"
if nm "$tmp/plain" | grep -q 'RuntimeProfileEnter'; then exit 1; fi
MEH_CORO_TRACE_OUTPUT="$tmp/missing" "$tmp/plain"
test ! -e "$tmp/missing"
MEH_CORO_TRACE_OUTPUT="$tmp/tasks" MEH_CORO_TRACE_EXTENDED=1 MEH_MEMORY_TRACE_OUTPUT="$tmp/memory" MEH_PROFILE_OUTPUT="$tmp/cpu" "$tmp/profile"
MEH_CORO_TRACE_OUTPUT="$tmp/short" MEH_CORO_TRACE_MAX_EVENTS=2 "$tmp/profile"
for f in tasks short memory cpu; do "$report" "$tmp/$f" > "$tmp/$f.json"; done
node - "$tmp" <<'JS'
const assert=require('assert').strict, fs=require('fs'), p=process.argv[2]
const read=name=>JSON.parse(fs.readFileSync(p+'/'+name+'.json'))
const t=read('tasks'), f=t.functions.find(x=>x.name==='main.Work')
assert.ok(f && +f.calls===1 && +f.completed===1)
assert.ok(+f.inclusiveNs >= +f.exclusiveNs)
assert.ok(+t.parkedNs>0 && +t.runningNs>0)
assert.ok(+t.eventCounts.register>0)
assert.ok(+read('short').dropped>0)
const m=read('memory')
assert.ok(m.sites.some(s=>s.stackPCs && +s.allocatedBytes>0 && +s.longestLifetimeNs>0))
assert.equal(read('cpu').capture,'cpu')
JS
