#!/usr/bin/env bash
set -euo pipefail
compiler=${1:?compiler path required}
stdlib=${2:?standard library path required}
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-arm64-neon.XXXXXX")
cleanup() {
	status=$?
	if (( status == 0 )); then rm -rf "$tmp"; else printf 'NEON test artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
timeout_bin=$(command -v gtimeout || command -v timeout)
objdump=$(sh "$root/scripts/llvm-tool.sh" llvm-objdump)
nm=$(sh "$root/scripts/llvm-tool.sh" llvm-nm)
fixture="$root/tests/toolchain/fixtures/arm64_neon_maps.meh"
printf 'NEON maps ok\n' > "$tmp/expected"
for mode in stack locals neon default llvm; do
	backend=''; pipeline=$mode
	if [[ $mode == default ]]; then pipeline=; fi
	if [[ $mode == llvm ]]; then backend=llvm; pipeline=stack; fi
	MEH_BACKEND=$backend MEH_ARM64_PIPELINE=$pipeline MEH_CACHE_DIR="$tmp/cache" \
		"$timeout_bin" -k 5 180 "$compiler" build "$fixture" --stdlib "$stdlib" \
		--runtime full --static-runtime --static-stdlib -O balanced -o "$tmp/$mode" --force \
		> "$tmp/$mode.log" 2>&1 || { cat "$tmp/$mode.log" >&2; exit 1; }
	"$timeout_bin" -k 5 20 "$tmp/$mode" > "$tmp/stdout" 2> "$tmp/stderr"
	cmp "$tmp/expected" "$tmp/stdout"
	[[ ! -s $tmp/stderr ]]
done
MEH_BACKEND= MEH_ARM64_PIPELINE= MEH_BACKEND_OBJECT_ONLY=1 MEH_CACHE_DIR="$tmp/cache" \
	"$timeout_bin" -k 5 60 "$compiler" build "$fixture" --stdlib "$stdlib" -O balanced \
	-o "$tmp/default.o" --force > "$tmp/default-object.log" 2>&1 || { cat "$tmp/default-object.log" >&2; exit 1; }
"$objdump" -d --no-show-raw-insn "$tmp/default.o" > "$tmp/default.disassembly"
rg -q 'ldr[[:space:]]+q0,' "$tmp/default.disassembly"
awk '/^fn neonUnsignedAdd/ { copying=1 } copying { print } copying && /^}/ { exit }' "$fixture" > "$tmp/short.meh"
cat >> "$tmp/short.meh" <<'MEH'
fn main()
{
	source = new([]uint64); destination = new([]uint64)
	for i = 0; i < 9; i += 1 { append(destination, uint64(0)); if i < 5 { append(source, uint64(i)) } }
	neonUnsignedAdd(destination, source, uint64(1))
}
MEH
for mode in stack neon; do
	MEH_BACKEND= MEH_ARM64_PIPELINE=$mode MEH_CACHE_DIR="$tmp/cache" \
		"$timeout_bin" -k 5 180 "$compiler" build "$tmp/short.meh" --stdlib "$stdlib" \
		--runtime full --static-runtime --static-stdlib -o "$tmp/short-$mode" --force \
		> "$tmp/short-$mode.log" 2>&1 || { cat "$tmp/short-$mode.log" >&2; exit 1; }
	set +e
	"$timeout_bin" -k 5 10 "$tmp/short-$mode" > "$tmp/short-$mode.stdout" 2> "$tmp/short-$mode.stderr"
	status=$?
	set -e
	[[ $status != 0 && $status != 124 && $status != 137 ]]
	rg -qi 'index|bounds' "$tmp/short-$mode.stdout" "$tmp/short-$mode.stderr"
done
for policy in balanced none debug size; do
	MEH_BACKEND= MEH_ARM64_PIPELINE=neon MEH_BACKEND_OBJECT_ONLY=1 MEH_CACHE_DIR="$tmp/cache" \
		"$timeout_bin" -k 5 60 "$compiler" build "$fixture" --stdlib "$stdlib" -O "$policy" \
		-o "$tmp/$policy.o" --force > "$tmp/object.log" 2>&1 || { cat "$tmp/object.log" >&2; exit 1; }
	# Local labels split --disassemble-symbols ranges, and Mach-O's ltmp0 can
	# hide the first function's display name. Use complete symbol address ranges.
	"$nm" -n --defined-only "$tmp/$policy.o" > "$tmp/symbols"
	function_code() {
		start=$(awk -v wanted="_$1" '$2 == "T" && $3 == wanted { print "0x" $1 }' "$tmp/symbols")
		[[ -n $start ]]
		end=$(awk -v wanted="_$1" '
			$2 == "T" && $3 == wanted { first=$1; found=1; next }
			found && $2 == "T" && $1 != first { print "0x" $1; printed=1; exit }
			END { if (!printed) print "0x7fffffffffffffff" }
		' "$tmp/symbols")
		"$objdump" -d --no-show-raw-insn --start-address="$start" --stop-address="$end" "$tmp/$policy.o" > "$tmp/disassembly"
	}
	for symbol in neonUnsignedAdd neonUnsignedSubtract neonSignedAnd neonSignedOr neonSignedXor neonFloatMultiply neonFloatAdd neonFloatSubtract neonFloatDivide; do
		function_code "$symbol"
		if [[ $policy == balanced ]]; then
			rg -q 'ldr[[:space:]]+q0,' "$tmp/disassembly"
			rg -q 'str[[:space:]]+q0,' "$tmp/disassembly"
		else
			if rg -q '(ldr|str)[[:space:]]+q0,' "$tmp/disassembly"; then
				printf 'unexpected vector lowering for %s/%s\n' "$policy" "$symbol" >&2; exit 1
			fi
		fi
	done
	if [[ $policy == balanced ]]; then
		for symbol in scalarFloatMultiply scalarFloat32Map scalarReduction scalarSignedAdd; do
			function_code "$symbol"
			if rg -q '(ldr|str)[[:space:]]+q0,' "$tmp/disassembly"; then
				printf 'unexpected vector lowering for %s\n' "$symbol" >&2; exit 1
			fi
		done
	fi
done
printf 'NEON maps: scalar parity, tails, overlap, alignment, IEEE bits and policy fallbacks pass\n'
