#!/bin/sh
set -eu
compiler=${1:?usage: darwin_arm64_nested_c_records_test.sh COMPILER STDLIB}
stdlib=${2:?usage: darwin_arm64_nested_c_records_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
timeout=$(command -v gtimeout || command -v timeout || true)
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] || {
	echo 'darwin_arm64_nested_c_records_test: compiler, stdlib and timeout are required' >&2
	exit 1
}
backends='darwin-arm64 llvm'
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
. "$root/scripts/bench-lib.sh"
bench_require_root "$root"
fixture="$MEH_BENCH_ROOT/darwin-arm64/c_extern_nested_records/main.meh"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-nested-c-records.XXXXXX")
cleanup()
{
	status=$?
	trap - EXIT
	if [ "$status" -eq 0 ]; then
		rm -rf "$tmp"
	else
		echo "darwin_arm64_nested_c_records_test: failure artifacts preserved in $tmp" >&2
	fi
	exit "$status"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
printf 'C extern nested records ok\n' > "$tmp/expected.stdout"
printf 'C extern nested records stderr ok\nmeh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"
for backend in $backends; do
	if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/$backend-cache" \
		"$timeout" -k 10 90 "$compiler" build "$fixture" -o "$tmp/$backend" \
		--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --force \
		> "$tmp/$backend.build.log" 2>&1; then
		cat "$tmp/$backend.build.log" >&2
		echo "darwin_arm64_nested_c_records_test: $backend build failed" >&2
		exit 1
	fi
	set +e
	MEH_LEAK=1 "$timeout" -k 5 10 "$tmp/$backend" > "$tmp/$backend.stdout" 2> "$tmp/$backend.stderr"
	rc=$?
	set -e
	if [ "$rc" -ne 0 ]; then
		cat "$tmp/$backend.stdout" "$tmp/$backend.stderr" >&2
		echo "darwin_arm64_nested_c_records_test: $backend runtime exited with status $rc" >&2
		exit 1
	fi
	if ! cmp "$tmp/expected.stdout" "$tmp/$backend.stdout" || ! cmp "$tmp/expected.stderr" "$tmp/$backend.stderr"; then
		diff -u "$tmp/expected.stdout" "$tmp/$backend.stdout" >&2 || true
		diff -u "$tmp/expected.stderr" "$tmp/$backend.stderr" >&2 || true
		echo "darwin_arm64_nested_c_records_test: $backend output or leak report differs" >&2
		exit 1
	fi
done
if [ "$backends" = 'darwin-arm64 llvm' ]; then
	cmp "$tmp/darwin-arm64.stdout" "$tmp/llvm.stdout"
	cmp "$tmp/darwin-arm64.stderr" "$tmp/llvm.stderr"
fi
cat > "$tmp/basic-large-result.meh" <<'MEH'
struct BasicNestedLeaf { first:int64; second:int64 }
struct BasicNestedLarge { leaf:BasicNestedLeaf; middle:int64; tail:int64 }
extern fn cBasicNestedLarge() BasicNestedLarge
fn basicLargeProbe() BasicNestedLarge { ret cBasicNestedLarge() }
MEH
set +e
MEH_CACHE_DIR="$tmp/basic-cache" "$timeout" -k 10 90 "$compiler" emit-ir \
	"$tmp/basic-large-result.meh" --stdlib "$stdlib" --freestanding -T none/arm64 \
	--runtime basic -o "$tmp/basic-large-result.ll" --force \
	> "$tmp/basic-large-result.log" 2>&1
rc=$?
set -e
if [ "$rc" -eq 0 ] || [ "$rc" -eq 124 ] || [ -e "$tmp/basic-large-result.ll" ] ||
	! grep -Fq "extern fn 'cBasicNestedLarge' cannot return large C record 'struct BasicNestedLarge' in the basic freestanding runtime" "$tmp/basic-large-result.log" ||
	! grep -Fq "$tmp/basic-large-result.meh:4:" "$tmp/basic-large-result.log"; then
	cat "$tmp/basic-large-result.log" >&2
	echo 'darwin_arm64_nested_c_records_test: basic runtime did not reject nested large C result' >&2
	exit 1
fi
cat > "$tmp/basic-small-result.meh" <<'MEH'
struct BasicNestedLeaf { value:int64 }
struct BasicNestedSmall { leaf:BasicNestedLeaf; tail:int64 }
extern fn cBasicNestedSmall() BasicNestedSmall
fn basicSmallProbe() BasicNestedSmall { ret cBasicNestedSmall() }
MEH
set +e
MEH_CACHE_DIR="$tmp/basic-small-cache" "$timeout" -k 10 90 "$compiler" emit-ir \
	"$tmp/basic-small-result.meh" --stdlib "$stdlib" --freestanding -T none/arm64 \
	--runtime basic -o "$tmp/basic-small-result.ll" --force \
	> "$tmp/basic-small-result.log" 2>&1
rc=$?
set -e
if [ "$rc" -eq 0 ] || [ "$rc" -eq 124 ] || [ -e "$tmp/basic-small-result.ll" ] ||
	! grep -Fq "cannot return nested C record 'struct BasicNestedSmall' in the basic freestanding runtime because reconstructing nested private records requires heap storage" "$tmp/basic-small-result.log" ||
	! grep -Fq "$tmp/basic-small-result.meh:4:" "$tmp/basic-small-result.log"; then
	cat "$tmp/basic-small-result.log" >&2
	echo 'darwin_arm64_nested_c_records_test: basic runtime did not reject nested small C result' >&2
	exit 1
fi
echo 'darwin_arm64_nested_c_records_test: nested C record argument and result ABI pass'
