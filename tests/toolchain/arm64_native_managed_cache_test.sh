#!/bin/sh
set -eu
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
compiler=${1:?fresh compiler required}
stdlib=${2:?standard library required}
work=$(mktemp -d "${TMPDIR:-/tmp/meh-build}/meh-arm64-managed-cache.XXXXXX")
cleanup() {
	result=$?
	if [ "$result" = 0 ]; then rm -rf "$work"; else printf 'ARM64 managed cache artefacts: %s\n' "$work" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
export MEH_CACHE_DIR="$work/cache"
mkdir "$work/src"

cat > "$work/src/keep.meh" <<'MEH'
@mod main
interface Adder
{
	fn Add(n:int64) int64
}
class Offset
{
	bias:int64
	fn Add(n:int64) int64 { ret self.bias + n }
}
fn measure(n:int64) int64
{
	label = "hi"
	if n > 0 { label = label + "!" }
	ret len(label)
}
fn weight(p:Pair) int64 { ret p.weight }
fn useCapture(base:int64, delta:int64) int64
{
	f = fn (x:int64) int64 { ret base + x }
	ret f(delta)
}
fn callIndirect(f:fn (int64) int64, x:int64) int64
{
	ret f(x)
}
fn useInterface(a:Adder, n:int64) int64
{
	ret a.Add(n)
}
fn taskWorker(n:int64)
{
	s = "ok"
	if n > 0 { s = s + "!" }
	_ = len(s)
}
fn spawnTask(n:int64) int64
{
	co taskWorker(n)
	ret n + 1
}
MEH
cat > "$work/src/main.meh" <<'MEH'
@mod main
fn worker() { }
fn main() int64
{
	co worker()
	p = new Pair
	p.first = 5; p.weight = 7
	o = new Offset
	o.bias = 4
	ret measure(2) + weight(p) + useCapture(2, 3) + callIndirect(fn (x:int64) int64 { ret x + 1 }, 2) + useInterface(o, 1) + spawnTask(1) + changed()
}
MEH
layout() {
	printf '@mod main\nstruct Pair\n{\n\tfirst:int64\n%s\n\tweight:int64\n}\n' "$1" > "$work/src/layout.meh"
}
build() {
	"$compiler" build "$work/src" --stdlib "$stdlib" --static -o "$work/probe" "$@" > "$work/build.log" 2>&1 ||
		{ cat "$work/build.log" >&2; exit 1; }
}
run() {
	result=0
	"$work/probe" || result=$?
	test "$result" -eq "$1"
}
compare_clean() {
	cp "$work/probe" "$work/incremental"
	build --force
	cmp "$work/incremental" "$work/probe"
}
reuse() {
	jq -e --arg symbol "$1" --argjson expected "$2" \
		'[.events[] | select(.kind=="reuse-native-function" and (.from|endswith("/keep.meh")) and (.to|endswith($symbol)))] | length == $expected' \
		"$record" >/dev/null
}

layout ''
printf '@mod main\nfn changed() int64 { ret 1 }\n' > "$work/src/change.meh"
build
run 26
printf '@mod main\nfn changed() int64 { ret 2 }\n' > "$work/src/change.meh"
record="$work/edit.json"
build --record "$record"
run 27
# measure needs the string-slot cancellation callback even when its body is cached.
reuse measure 1
reuse weight 1
reuse useCapture 1
reuse callIndirect 1
reuse useInterface 1
reuse spawnTask 1
reuse taskWorker 1
compare_clean
layout '	middle:int64'
record="$work/layout.json"
build --record "$record"
run 27
reuse measure 1
reuse weight 0
reuse useCapture 1
reuse callIndirect 1
reuse useInterface 1
reuse spawnTask 1
compare_clean
echo 'Passed ARM64 managed source reuse, cleanup callback replay and record layout invalidation'
