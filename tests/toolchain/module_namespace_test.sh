#!/bin/sh
set -eu
compiler=${1:?compiler path required}
stdlib=${2:?standard-library path required}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-module-namespace.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
timeout=$(command -v timeout || command -v gtimeout)
mkdir -p "$tmp/storage" "$tmp/records"
touch "$tmp/mehkfile"
cat > "$tmp/records/types.meh" <<'MEH'
@mod alternate
const Other:int64 = 9
const hidden:int64 = 11
MEH
cat > "$tmp/storage/types.meh" <<'MEH'
@mod records
struct Record { code:int64 }
mut Global:Record
const Label:string = "namespace"
struct hidden { code:int64 }
const hiddenConstant:int64 = 5
mut hiddenGlobal:int64 = 8
fn hiddenFunction() int64 { ret hiddenConstant }
MEH
cat > "$tmp/qualified.meh" <<'MEH'
@inc ./storage
@inc records
fn main()
{
	value = new records.Record{code:7}
	records.Global = value
	if records.Global.code != 7 or records.Label != "namespace" or alternate.Other != 9 { exit(1) }
	println("qualified namespace ok")
}
MEH
cat > "$tmp/test.meh" <<'MEH'
@inc test
@inc ./storage
@testinc storage
@testinc ./storage
fn testNamespace(t:test.Tester)
{
	value:records.hidden = new records.hidden{code:7}
	t.equal(value.code, 7, "private record")
	t.equal(records.hiddenConstant, 5, "private constant")
	t.equal(records.hiddenGlobal, 8, "private global")
	t.equal(records.hiddenFunction(), 5, "private function")
}
MEH
cat > "$tmp/private.meh" <<'MEH'
@inc ./storage
fn main()
{
	value:records.hidden = new records.hidden{code:7}
	println(records.hiddenGlobal)
}
MEH
cat > "$tmp/rejected.meh" <<'MEH'
@testinc ./storage
fn main() {}
MEH
cat > "$tmp/collision.meh" <<'MEH'
@inc test
@testinc ./storage
@inc records
fn testCollision(t:test.Tester) { t.equal(alternate.hidden, 11, "ordinary import remains private") }
MEH
for backend in llvm darwin-arm64
do
	MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/$backend-cache" \
		"$timeout" -k 5 60 "$compiler" build "$tmp/qualified.meh" -o "$tmp/$backend" \
		--stdlib "$stdlib" --static-runtime --static-stdlib --force > "$tmp/$backend.log" 2>&1 || {
		cat "$tmp/$backend.log" >&2; exit 1
	}
	"$timeout" -k 2 10 "$tmp/$backend" > "$tmp/$backend.stdout" 2> "$tmp/$backend.stderr"
	printf 'qualified namespace ok\n' > "$tmp/expected"
	cmp "$tmp/expected" "$tmp/$backend.stdout"
	[ ! -s "$tmp/$backend.stderr" ]
	MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/$backend-cache" \
		"$timeout" -k 5 60 "$compiler" test "$tmp/test.meh" \
		--stdlib "$stdlib" --static-runtime --static-stdlib > "$tmp/test-$backend.log" 2>&1 || {
		cat "$tmp/test-$backend.log" >&2; exit 1
	}
	grep -q '^ok testNamespace' "$tmp/test-$backend.log"
done
set +e
MEH_CACHE_DIR="$tmp/check-cache" "$timeout" -k 5 20 "$compiler" check "$tmp/private.meh" \
	--stdlib "$stdlib" > "$tmp/private.log" 2>&1
private_rc=$?
MEH_CACHE_DIR="$tmp/check-cache" "$timeout" -k 5 20 "$compiler" check "$tmp/rejected.meh" \
	--stdlib "$stdlib" > "$tmp/rejected.log" 2>&1
rejected_rc=$?
MEH_CACHE_DIR="$tmp/check-cache" "$timeout" -k 5 60 "$compiler" test "$tmp/collision.meh" \
	--stdlib "$stdlib" --static-runtime --static-stdlib > "$tmp/collision.log" 2>&1
collision_rc=$?
set -e
[ "$private_rc" = 1 ] && grep -q 'private type' "$tmp/private.log" && grep -q 'private global' "$tmp/private.log" && grep -Fq "$tmp/private.meh:4" "$tmp/private.log" || {
	cat "$tmp/private.log" >&2; exit 1
}
[ "$rejected_rc" = 1 ] && grep -q '@testinc is only available to mehc test' "$tmp/rejected.log" || {
	cat "$tmp/rejected.log" >&2; exit 1
}
[ "$collision_rc" = 1 ] && grep -q 'private constant' "$tmp/collision.log" && grep -Fq "$tmp/collision.meh:4" "$tmp/collision.log" || {
	cat "$tmp/collision.log" >&2; exit 1
}
printf 'module_namespace_test: ok\n'
