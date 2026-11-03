#!/bin/sh
set -eu

compiler=${1:?usage: darwin_arm64_c_extern_tuple_records_test.sh COMPILER STDLIB}
stdlib=${2:?usage: darwin_arm64_c_extern_tuple_records_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
timeout=$(command -v gtimeout || command -v timeout || true)
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] || {
	echo 'darwin_arm64_c_extern_tuple_records_test: compiler, stdlib and timeout are required' >&2
	exit 1
}

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
. "$root/scripts/bench-lib.sh"
bench_require_root "$root"
fixture_dir="$MEH_BENCH_ROOT/darwin-arm64/c_extern_tuple_records"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-c-extern-tuple-records.XXXXXX")
cleanup()
{
	status=$?
	trap - EXIT
	if [ "$status" -eq 0 ]; then
		rm -rf "$tmp"
	else
		echo "darwin_arm64_c_extern_tuple_records_test: failure artifacts preserved in $tmp" >&2
	fi
	exit "$status"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
printf 'C extern tuple records ok\n' > "$tmp/expected.stdout"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"

for backend in llvm darwin-arm64; do
	if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/$backend-cache" \
		"$timeout" -k 10 90 "$compiler" build "$fixture_dir/main.meh" -o "$tmp/$backend" \
		--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --force \
		> "$tmp/$backend.build.log" 2>&1; then
		cat "$tmp/$backend.build.log" >&2
		echo "darwin_arm64_c_extern_tuple_records_test: $backend build failed" >&2
		exit 1
	fi
	set +e
	MEH_LEAK=1 "$timeout" -k 5 10 "$tmp/$backend" > "$tmp/$backend.stdout" 2> "$tmp/$backend.stderr"
	rc=$?
	set -e
	if [ "$rc" -ne 0 ]; then
		cat "$tmp/$backend.stdout" "$tmp/$backend.stderr" >&2
		echo "darwin_arm64_c_extern_tuple_records_test: $backend runtime exited with status $rc" >&2
		exit 1
	fi
	if ! cmp "$tmp/expected.stdout" "$tmp/$backend.stdout" || ! cmp "$tmp/expected.stderr" "$tmp/$backend.stderr"; then
		diff -u "$tmp/expected.stdout" "$tmp/$backend.stdout" >&2 || true
		diff -u "$tmp/expected.stderr" "$tmp/$backend.stderr" >&2 || true
		echo "darwin_arm64_c_extern_tuple_records_test: $backend output or leak report differs" >&2
		exit 1
	fi
done

cat > "$tmp/basic-tuple.meh" <<'MEH'
struct BasicPair { left:int64; right:int64 }
extern fn cBasicTuple() int64, BasicPair
fn basicTupleProbe()
{
	value, pair = cBasicTuple()
}
MEH
set +e
MEH_CACHE_DIR="$tmp/basic-cache" "$timeout" -k 10 90 "$compiler" emit-ir \
	"$tmp/basic-tuple.meh" --stdlib "$stdlib" --freestanding -T none/arm64 \
	--runtime basic -o "$tmp/basic-tuple.ll" --force > "$tmp/basic-tuple.log" 2>&1
rc=$?
set -e
if [ "$rc" -eq 0 ] || [ "$rc" -eq 124 ] || [ "$rc" -eq 137 ] || [ -e "$tmp/basic-tuple.ll" ] ||
	! grep -Fq "cannot return a C record in a tuple in the basic freestanding runtime" "$tmp/basic-tuple.log" ||
	! grep -Fq "$tmp/basic-tuple.meh:5:" "$tmp/basic-tuple.log"; then
	cat "$tmp/basic-tuple.log" >&2
	echo 'darwin_arm64_c_extern_tuple_records_test: basic runtime did not reject allocated tuple record result' >&2
	exit 1
fi

# LLVM IR emission currently accepts these union-field C result signatures.
# This gate checks the direct backend's unsupported result shapes, not backend
# rejection parity.
cat > "$tmp/direct-single-result.meh" <<'MEH'
union U { integer:int64; fraction:float64 }
struct R { value:U }
extern fn cUnionRecord() R
fn main() { cUnionRecord() }
MEH
cat > "$tmp/direct-tuple-result.meh" <<'MEH'
union U { integer:int64; fraction:float64 }
struct R { value:U }
extern fn cUnionTuple() int64, R, int64
fn main() { before, value, after = cUnionTuple(); _ = before; _ = value; _ = after }
MEH
cat > "$tmp/direct-method-result.meh" <<'MEH'
union U { integer:int64; fraction:float64 }
struct R { value:U }
extern fn cUnionRecord() R
class RecordReader
{
	fn read() { cUnionRecord() }
}
fn main()
{
	reader = new RecordReader
	reader.read()
}
MEH

cat > "$tmp/direct-method-signature-result.meh" <<'MEH'
union U { integer:int64; fraction:float64 }
struct R { value:U }
extern fn cUnionRecord() R
class RecordReader
{
	fn read() R { ret cUnionRecord() }
}
fn main()
{
	reader = new RecordReader
	result = reader.read()
	_ = result
}
MEH

reject_direct_union_result()
{
	name=$1
	line=$2
	function_name=$3
	diagnostic=${4:-supports scalar and pointer-sized C results only}
	source="$tmp/direct-$name.meh"
	output="$tmp/direct-$name.o"
	log="$tmp/direct-$name.log"
	set +e
	MEH_BACKEND= MEH_BACKEND_OBJECT_ONLY=1 MEH_CACHE_DIR="$tmp/direct-cache-$name" \
		"$timeout" -k 10 90 "$compiler" build "$source" -o "$output" \
		--stdlib "$stdlib" --force > "$log" 2>&1
	rc=$?
	set -e
	if [ "$rc" -eq 0 ] || [ "$rc" -eq 124 ] || [ "$rc" -eq 137 ] || [ -e "$output" ] ||
		! grep -Fq "$diagnostic for '$function_name'" "$log" ||
		! grep -Fq "$source:$line" "$log"; then
		cat "$log" >&2
		echo "darwin_arm64_c_extern_tuple_records_test: direct backend did not reject $name at source line $line" >&2
		exit 1
	fi
}

reject_direct_union_result single-result 4 cUnionRecord
reject_direct_union_result tuple-result 4 cUnionTuple
reject_direct_union_result method-result 6 cUnionRecord
# Methods can return ordinary records. Reject this nested union at the C call,
# retaining the same source-line and no-output checks as the other call forms.
reject_direct_union_result method-signature-result 6 cUnionRecord

cat > "$tmp/direct-unused-results.meh" <<'MEH'
union U { integer:int64; fraction:float64 }
struct R { value:U }
extern fn cUnionRecord() R
extern fn cUnionTuple() int64, R, int64
class RecordReader { fn read() { cUnionRecord() }; fn result() R { ret cUnionRecord() } }
fn unused()
{
	value = cUnionRecord()
	before, record, after = cUnionTuple()
}
fn main() { println("unused result declarations ok") }
MEH
if ! MEH_BACKEND= MEH_BACKEND_OBJECT_ONLY=1 MEH_CACHE_DIR="$tmp/direct-cache-unused" \
	"$timeout" -k 10 90 "$compiler" build "$tmp/direct-unused-results.meh" \
	-o "$tmp/direct-unused-results.o" --stdlib "$stdlib" --force \
	> "$tmp/direct-unused-results.log" 2>&1; then
	cat "$tmp/direct-unused-results.log" >&2
	echo 'darwin_arm64_c_extern_tuple_records_test: direct backend rejected unused C result declarations' >&2
	exit 1
fi

echo 'darwin_arm64_c_extern_tuple_records_test: C extern tuple record ABI pass'
