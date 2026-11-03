#!/bin/sh
set -eu
compiler=${1:?usage: borrowed_return_origin_test.sh COMPILER STDLIB}
stdlib=${2:?usage: borrowed_return_origin_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
limit=$(command -v gtimeout || command -v timeout)
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
temporary_root=${TMPDIR:-"$root/.bench-work"}
mkdir -p "$temporary_root"
tmp=$(mktemp -d "$temporary_root/meh-borrowed-return-origin.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$tmp"; else printf 'Borrowed-return artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
cat > "$tmp/common" <<'MEH'
mut Seed:int64 = 17
class Payload { value:int64 }
struct Data { value:string }
fn fresh() string { ret "changed " + Seed.str() }
fn freshPair() string, int64 { ret fresh(), 7 }
fn identity(value:borrow[string]) borrow(value) string { ret value }
fn pair(value:borrow[string]) borrow(value) string, int64 { ret value, 7 }
extern fn Unbox(value:borrow[any]) borrow(value) Payload
fn main() {}
MEH
check()
{
	name=$1; expected=$2; definition=$3
	mkdir "$tmp/$name"
	cat "$tmp/common" > "$tmp/$name/main.meh"
	printf '%s\n' "$definition" >> "$tmp/$name/main.meh"
	status=0
	"$limit" -k 2 30 "$compiler" check "$tmp/$name/main.meh" --stdlib "$stdlib" > "$tmp/$name.log" 2>&1 || status=$?
	if [ "$expected" = accept ]; then
		[ "$status" = 0 ] || { cat "$tmp/$name.log" >&2; exit 1; }
	else
		[ "$status" = 1 ] && grep -F "borrowed result must return its source parameter 'value'" "$tmp/$name.log" > /dev/null || { cat "$tmp/$name.log" >&2; exit 1; }
	fi
}
check direct accept 'fn View(value:borrow[string]) borrow(value) string { ret value }'
check manual-direct accept '@manual fn View(value:borrow[string]) borrow(value) string { ret value }'
check self-assignment accept 'fn View(value:borrow[string]) borrow(value) string { value = value; ret value }'
check forwarding accept 'fn View(value:borrow[string]) borrow(value) string { ret identity(value) }'
check branch-preserves accept 'fn View(value:borrow[string], flag:bool) borrow(value) string { if flag { value = value }; ret value }'
check restored accept 'fn View(value:borrow[string]) borrow(value) string { saved = value; value = fresh(); value = saved; ret value }'
check multi-preserves accept 'fn View(value:borrow[string]) borrow(value) string { tag:int64 = 0; value, tag = pair(value); ret value }'
check replacement reject 'fn View(value:borrow[string]) borrow(value) string { value = fresh(); ret value }'
check manual-replacement reject '@manual fn View(value:borrow[string]) borrow(value) string { value = fresh(); ret value }'
check branch-replacement reject 'fn View(value:borrow[string], flag:bool) borrow(value) string { if flag { value = fresh() }; ret value }'
check loop-replacement reject 'fn View(value:borrow[string], flag:bool) borrow(value) string { for flag { value = fresh(); break }; ret value }'
check compound-replacement reject 'fn View(value:borrow[string]) borrow(value) string { value += "changed"; ret value }'
check forward-replacement reject 'fn View(value:borrow[string]) borrow(value) string { value = fresh(); ret identity(value) }'
check multi-replacement reject 'fn View(value:borrow[string]) borrow(value) string { tag:int64 = 0; value, tag = freshPair(); ret value }'
check shadow reject 'fn View(value:borrow[string]) borrow(value) string { if true { value:string = fresh(); ret value }; ret value }'
check record-copy reject 'fn View(value:borrow[Data]) borrow(value) Data { value = value; ret value }'
check class-replacement reject 'fn View(value:borrow[Payload]) borrow(value) Payload { value = new Payload; ret value }'
check reboxed reject 'fn View(value:borrow[any]) borrow(value) any { value = Unbox(value); ret value }'
check lambda-direct accept 'fn View() { callback = fn(value:borrow[string]) borrow(value) string { ret value } }'
check lambda-forward accept 'fn View() { callback = fn(value:borrow[string]) borrow(value) string, int64 { ret pair(value) } }'
check lambda-replacement reject 'fn View() { callback = fn(value:borrow[string]) borrow(value) string { value = fresh(); ret value } }'
check lambda-shadow reject 'fn View() { callback = fn(value:borrow[string]) borrow(value) string { if true { value:string = fresh(); ret value }; ret value } }'
printf 'Borrowed return origins: 22 checks passed\n'
