#!/bin/sh
set -eu

compiler=${1:?usage: darwin_arm64_raw_volatile_test.sh COMPILER STDLIB}
stdlib=${2:?usage: darwin_arm64_raw_volatile_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
timeout=$(command -v gtimeout || command -v timeout || true)
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] || {
	echo 'darwin_arm64_raw_volatile_test: compiler, stdlib and timeout are required' >&2
	exit 1
}

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
fixture="$root/tests/toolchain/fixtures/raw_volatile_roundtrip.meh"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-darwin-arm64-raw-volatile.XXXXXX")
cleanup()
{
	status=$?
	trap - EXIT
	if [ "$status" -eq 0 ]; then rm -rf "$tmp"; else echo "darwin_arm64_raw_volatile_test: artifacts preserved in $tmp" >&2; fi
	exit "$status"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
printf 'raw volatile widths ok\n' > "$tmp/expected.stdout"

for backend in llvm darwin-arm64; do
	if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/$backend-cache" \
		"$timeout" -k 10 90 "$compiler" build "$fixture" -o "$tmp/$backend" \
		--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --force \
		> "$tmp/$backend.build.log" 2>&1; then
		cat "$tmp/$backend.build.log" >&2
		echo "darwin_arm64_raw_volatile_test: $backend build failed" >&2
		exit 1
	fi
	set +e
	"$timeout" -k 5 10 "$tmp/$backend" > "$tmp/$backend.stdout" 2> "$tmp/$backend.stderr"
	rc=$?
	set -e
	if [ "$rc" -ne 0 ] || ! cmp -s "$tmp/expected.stdout" "$tmp/$backend.stdout" || [ -s "$tmp/$backend.stderr" ]; then
		cat "$tmp/$backend.stdout" "$tmp/$backend.stderr" >&2
		echo "darwin_arm64_raw_volatile_test: $backend runtime differed (status $rc)" >&2
		exit 1
	fi
done

objdump=$(sh "$root/scripts/llvm-tool.sh" llvm-objdump)
if ! MEH_BACKEND= MEH_BACKEND_OBJECT_ONLY=1 MEH_CACHE_DIR="$tmp/darwin-arm64-cache" \
	"$timeout" -k 10 90 "$compiler" build "$fixture" --stdlib "$stdlib" \
	-Obalanced -o "$tmp/named.o" --force > "$tmp/named.build.log" 2>&1; then
	cat "$tmp/named.build.log" >&2
	exit 1
fi
"$objdump" -d --no-show-raw-insn "$tmp/named.o" > "$tmp/named.disassembly"
awk '/<_namedOffsetLoad>:/ {copying=1; next} copying && /<_/ {exit} copying {print}' \
	"$tmp/named.disassembly" > "$tmp/load.disassembly"
grep -Eq 'ldr[[:space:]]+x0, \[x0, #0x60\]' "$tmp/load.disassembly" || {
	cat "$tmp/load.disassembly" >&2
	echo 'named raw offset did not use the immediate access' >&2
	exit 1
}
awk '/<_namedValueStore>:/ {copying=1; next} copying && /<_/ {exit} copying {print}' \
	"$tmp/named.disassembly" > "$tmp/store.disassembly"
grep -Eq 'str[[:space:]]+x0, \[x9, #0x80\]' "$tmp/store.disassembly" || {
	cat "$tmp/store.disassembly" >&2
	echo 'named raw value did not use the immediate access' >&2
	exit 1
}

echo 'darwin_arm64_raw_volatile_test: volatile and ordinary raw widths pass'
