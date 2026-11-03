#!/bin/sh
set -eu
compiler=${1:?usage: collection_assignment_test.sh COMPILER STDLIB}
stdlib=${2:?usage: collection_assignment_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-collection-assignment.XXXXXX")
cleanup()
{
	status=$?
	trap - EXIT
	if [ "$status" -eq 0 ]; then rm -rf "$tmp"; else echo "collection_assignment_test: artifacts preserved in $tmp" >&2; fi
	exit "$status"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
timeout=$(command -v gtimeout || command -v timeout || true)
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] || exit 1

# Each alias shares mutable storage, so changing its element identity is unsafe.
while read -r kind source target; do
	{
		printf 'interface Reader { fn Read() int64 }\nclass Item { fn Read() int64 { ret 17 } }\n'
		printf 'fn declaration() { source=new(%s); target:%s=source }\n' "$source" "$target"
		printf 'fn reassignment() { source=new(%s); target=new(%s); target=source }\n' "$source" "$target"
		printf 'fn consume(value:%s) {}\nfn argument() { consume(new(%s)) }\n' "$target" "$source"
		printf 'fn produce() %s { source=new(%s); ret source }\nfn main() {}\n' "$target" "$source"
		printf 'fn inferred() { source=new(%s); target=new(%s); values=list(source,target); free(values) }\n' "$source" "$target"
	} > "$tmp/$kind.meh"
	if "$timeout" -k 2 20 "$compiler" check "$tmp/$kind.meh" --stdlib "$stdlib" > "$tmp/$kind.log" 2>&1; then
		echo "collection_assignment_test: accepted incompatible $kind aliases" >&2; exit 1
	fi
	for expected in "cannot initialise 'target'" 'cannot assign' "argument 1 to function 'consume' requires" 'return value 1 must be' 'list() elements must all share one type'; do
		grep -Fq "$expected" "$tmp/$kind.log" || { cat "$tmp/$kind.log" >&2; exit 1; }
	done
done <<'CASES'
list []string []int64
list-width []int64 []int32
nested [][]string [][]int64
map-key map[string]int64 map[int64]int64
map-value map[string]string map[string]int64
map-nested map[string][]string map[string][]int64
set set[string] set[int64]
channel chan[string] chan[int64]
channel-nested chan[[]string] chan[[]int64]
list-interface []Item []Reader
map-interface map[string]Item map[string]Reader
channel-interface chan[Item] chan[Reader]
CASES

printf 'mut Value:[]int64 = ([nil])\nfn main() {}\n' > "$tmp/grouped-global.meh"
if "$compiler" check "$tmp/grouped-global.meh" --stdlib "$stdlib" > "$tmp/grouped-global.log" 2>&1; then
	echo 'collection_assignment_test: accepted incompatible grouped global literal' >&2; exit 1
fi
grep -q 'list literal element is nil, expected int64' "$tmp/grouped-global.log" || { cat "$tmp/grouped-global.log" >&2; exit 1; }

cat > "$tmp/function-inference.meh" <<'FUNCTIONS'
fn text(value:string) string { ret value }
fn number(value:int64) int64 { ret value }
fn main() { values=list(text,number); free(values) }
FUNCTIONS
if "$compiler" check "$tmp/function-inference.meh" --stdlib "$stdlib" > "$tmp/function-inference.log" 2>&1; then
	echo 'collection_assignment_test: accepted incompatible inferred function signatures' >&2; exit 1
fi
grep -Fq 'list() elements must all share one type' "$tmp/function-inference.log" || { cat "$tmp/function-inference.log" >&2; exit 1; }

# Inference keeps the first element's type. A compatible numeric family alone
# cannot justify a narrowing conversion or changing integer storage to float.
for constructor in list set; do
	cat > "$tmp/numeric-$constructor.meh" <<NUMERIC
fn floatToInt() { value:float64=2.5; values=$constructor(int64(1),value); free(values) }
fn signedNarrow() { value:int64=300; values=$constructor(int8(1),value); free(values) }
fn unsignedNarrow() { value:uint64=300; values=$constructor(uint8(1),value); free(values) }
fn floatNarrow() { value:float64=2.5; values=$constructor(float32(1),value); free(values) }
fn positiveRange() { values=$constructor(int8(1),128); free(values) }
fn negativeRange() { values=$constructor(int8(1),-129); free(values) }
fn floatRange() { values=$constructor(float32(1),1e40); free(values) }
fn main() {}
NUMERIC
	if "$compiler" check "$tmp/numeric-$constructor.meh" --stdlib "$stdlib" > "$tmp/numeric-$constructor.log" 2>&1; then
		echo "collection_assignment_test: accepted unsafe numeric $constructor elements" >&2; exit 1
	fi
	count=$(grep -Fc "$constructor() elements must all share one type" "$tmp/numeric-$constructor.log" || true)
	[ "$count" -eq 7 ] || { cat "$tmp/numeric-$constructor.log" >&2; exit 1; }
done

for kind in literal constructor set method callback intrinsic; do
	case "$kind" in
	literal) body='values=[noValue()]' ;;
	constructor) body='values=list(noValue())' ;;
	set) body='values=set(noValue())' ;;
	method) body='emitter=new Emitter; values=[emitter.Emit()]' ;;
	callback) body='callback:fn ()=noValue; values=[callback()]' ;;
	intrinsic) body='values=[wait(0)]' ;;
	esac
	printf 'fn noValue() {}\nclass Emitter { fn Emit() {} }\nfn main() { %s }\n' "$body" > "$tmp/void-$kind.meh"
	if "$compiler" check "$tmp/void-$kind.meh" --stdlib "$stdlib" > "$tmp/void-$kind.log" 2>&1; then
		echo "collection_assignment_test: accepted a no-result $kind element" >&2; exit 1
	fi
	grep -Fq 'collection element must produce a value' "$tmp/void-$kind.log" || { cat "$tmp/void-$kind.log" >&2; exit 1; }
done
for kind in literal constructor global; do
	case "$kind" in
	literal) printf 'fn main() { values=[nil] }\n' ;;
	constructor) printf 'fn main() { values=list(nil) }\n' ;;
	global) printf 'mut Values=[nil]\nfn main() {}\n' ;;
	esac > "$tmp/nil-$kind.meh"
	if "$compiler" check "$tmp/nil-$kind.meh" --stdlib "$stdlib" > "$tmp/nil-$kind.log" 2>&1; then
		echo "collection_assignment_test: accepted untyped nil $kind elements" >&2; exit 1
	fi
	grep -Fq 'cannot infer a list element type from nil' "$tmp/nil-$kind.log" || { cat "$tmp/nil-$kind.log" >&2; exit 1; }
done
printf 'fn main() { values:[]int64=[] }\n' > "$tmp/empty.meh"
if "$compiler" check "$tmp/empty.meh" --stdlib "$stdlib" > "$tmp/empty.log" 2>&1; then
	echo 'collection_assignment_test: accepted unsupported empty literal' >&2; exit 1
fi
grep -Fq 'use new([]int) for an empty typed list' "$tmp/empty.log" || { cat "$tmp/empty.log" >&2; exit 1; }

printf 'collection assignments ok\n' > "$tmp/expected.stdout"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"
for backend in native llvm; do
	MEH_BACKEND="${backend#native}" MEH_CACHE_DIR="$tmp/cache-$backend" "$timeout" -k 5 90 "$compiler" \
		build "$root/tests/toolchain/collection_assignment.meh" --stdlib "$stdlib" \
		--runtime full --static-runtime --static-stdlib --force -o "$tmp/$backend" > "$tmp/$backend.build.log" 2>&1 || {
		cat "$tmp/$backend.build.log" >&2; exit 1
	}
	MEH_LEAK=1 "$timeout" -k 2 10 "$tmp/$backend" > "$tmp/$backend.stdout" 2> "$tmp/$backend.stderr" || {
		cat "$tmp/$backend.stdout" "$tmp/$backend.stderr" >&2; exit 1
	}
	cmp "$tmp/expected.stdout" "$tmp/$backend.stdout"
	cmp "$tmp/expected.stderr" "$tmp/$backend.stderr"
done
echo 'collection_assignment_test: incompatible aliases rejected; contextual literals, equivalent types and generic calls verified on both backends'
