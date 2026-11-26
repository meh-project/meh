#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: darwin_native_loop_unroll_test.sh COMPILER [STDLIB]}
stdlib=${2:-$root/stdlib}
work=$(mktemp -d "${TMPDIR:-/tmp/meh-build}/meh-native-loop.XXXXXX")
cleanup() { result=$?; if [ "$result" = 0 ]; then rm -rf "$work"; else printf 'Loop artefacts: %s\n' "$work" >&2; fi; }
trap cleanup EXIT
export MEH_EXTERNAL_TOOLS=deny MEH_CACHE_DIR="$work/cache"
fixture="$root/tests/toolchain/fixtures/native_loop_unroll/main.meh"

expect_loop() {
	name=$1; expected=$2
	if ! awk -v name="$name" -v expected="$expected" '
		/:$/ {
			active = $0 ~ ("[_.]" name ":$")
			if (active) found = 1
		}
		active && $2 ~ /^(b([.][a-z]+)?|cbn?z|tbn?z|j[a-z]+)$/ && $NF ~ /^0x[0-9a-f]+$/ {
			from = $1; to = $NF; sub(/^0+/, "", from); sub(/^0x0*/, "", to)
			if (length(to) < length(from) || (length(to) == length(from) && "x" to < "x" from)) backwards = 1
		}
		END { exit !(found && backwards + 0 == expected) }
	' "$work/disassembly"; then
		printf '%s %s %s expected loop back edge %s\n' "$cpu" "$mode" "$name" "$expected" >&2
		exit 1
	fi
}

for cpu in arm64 amd64; do
	run_arch=$cpu; if [ "$cpu" = amd64 ]; then run_arch=x86_64; fi
	for mode in none balanced speed size; do
		if ! "$compiler" build "$fixture" --stdlib "$stdlib" --target "darwin/$cpu" --runtime none \
			--linker=mld --opt "$mode" --strip never --force -o "$work/probe" >"$work/build.log" 2>&1; then
			cat "$work/build.log" >&2; exit 1
		fi
		/usr/bin/arch "-$run_arch" "$work/probe"
		otool -tv "$work/probe" >"$work/disassembly"
		small=1; extended=1; pressure=1
		case "$mode" in
			balanced) small=0; pressure=0 ;;
			speed) small=0; extended=0 ;;
		esac
		expect_loop small "$small"
		expect_loop descending "$small"
		expect_loop extended "$extended"
		expect_loop unsigned "$extended"
		expect_loop pressure "$pressure"
		tiny=0; if [ "$mode" = none ]; then tiny=1; fi
		expect_loop tiny "$tiny"
		expect_loop strideTiny "$tiny"
		expect_loop strideWrap 1
		expect_loop strideMiss 1
		if [ "$mode" != size ]; then
			expect_loop strideUp "$small"
			expect_loop strideDown "$small"
			expect_loop strideExact "$small"
		fi
		expect_loop dynamic 1
		expect_loop changesIndex 1
		expect_loop transfers 1
		expect_loop floatLoop "$small"
		expect_loop int32Loop "$small"
		expect_loop branchLoop "$small"
		expect_loop speedShort16 "$extended"
		expect_loop floatPressure "$pressure"
	done
done
printf 'Native loop trip counts, profitability and fallback passed on macOS ARM64 and AMD64\n'
