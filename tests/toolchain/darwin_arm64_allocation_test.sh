#!/usr/bin/env bash
set -euo pipefail
compiler=${1:?compiler path required}
stdlib=${2:?standard library path required}
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-arm64-allocation-abi.XXXXXX")
cleanup() {
	status=$?
	if (( status == 0 )); then rm -rf "$tmp"; else printf 'allocation ABI test artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
timeout_bin=$(command -v gtimeout || command -v timeout)
objdump=$(sh "$root/scripts/llvm-tool.sh" llvm-objdump)
fixture="$root/tests/toolchain/fixtures/arm64_machine_allocation.meh"
printf 'local allocation ok\n' > "$tmp/expected"
for mode in stack locals llvm; do
	backend=''; pipeline=$mode
	if [[ $mode == llvm ]]; then backend=llvm; pipeline=stack; fi
	MEH_BACKEND=$backend MEH_ARM64_PIPELINE=$pipeline MEH_CACHE_DIR="$tmp/cache" \
		"$timeout_bin" -k 5 180 "$compiler" build "$fixture" --stdlib "$stdlib" \
		--runtime full --static-runtime --static-stdlib -O balanced -o "$tmp/$mode" --force \
		> "$tmp/$mode.log" 2>&1 || { cat "$tmp/$mode.log" >&2; exit 1; }
	"$timeout_bin" -k 5 20 "$tmp/$mode" > "$tmp/stdout" 2> "$tmp/stderr"
	cmp "$tmp/expected" "$tmp/stdout"
	[[ ! -s $tmp/stderr ]]
	if [[ $mode != llvm ]]; then
		MEH_BACKEND= MEH_ARM64_PIPELINE=$mode MEH_BACKEND_OBJECT_ONLY=1 MEH_CACHE_DIR="$tmp/cache" \
			"$timeout_bin" -k 5 60 "$compiler" build "$fixture" --stdlib "$stdlib" -O balanced \
			-o "$tmp/$mode.o" --force > "$tmp/object.log" 2>&1 || { cat "$tmp/object.log" >&2; exit 1; }
		"$objdump" -d --no-show-raw-insn --disassemble-symbols=_allocationRecursive "$tmp/$mode.o" > "$tmp/$mode.disassembly"
		# --disassemble-symbols stops at local loop labels on Mach-O. Keep
		# local blocks through the next global function, including epilogues.
		"$objdump" -d --no-show-raw-insn "$tmp/$mode.o" > "$tmp/$mode-full.disassembly"
		for function in Loop Pressure; do
			awk -v symbol="_allocation$function" '
				$2 == ("<" symbol ">:") { copying=1; print; next }
				copying && $2 ~ /^<_/ { exit }
				copying { print }
			' "$tmp/$mode-full.disassembly" > "$tmp/$mode-$function.disassembly"
		done
	fi
done
# Recursive callers and callees must save/restore both preserved register banks.
rg -q 'str[[:space:]]+x19,' "$tmp/locals.disassembly"
rg -q 'ldr[[:space:]]+x19,' "$tmp/locals.disassembly"
rg -q 'str[[:space:]]+d8,' "$tmp/locals.disassembly"
rg -q 'ldr[[:space:]]+d8,' "$tmp/locals.disassembly"
# C argument-pack loads must leave numeric locals eligible for allocation.
# The executed loop checks FP state across fabs; pressure checks GPR spills
# across llabs. Previously both silently fell back on derived SP addresses.
rg -q 'str[[:space:]]+d8,' "$tmp/locals-Loop.disassembly"
rg -q 'ldr[[:space:]]+d8,' "$tmp/locals-Loop.disassembly"
rg -q 'str[[:space:]]+x19,' "$tmp/locals-Pressure.disassembly"
rg -q 'ldr[[:space:]]+x19,' "$tmp/locals-Pressure.disassembly"
for policy in none debug size; do
	for mode in stack locals; do
		MEH_BACKEND= MEH_ARM64_PIPELINE=$mode MEH_BACKEND_OBJECT_ONLY=1 MEH_CACHE_DIR="$tmp/cache" \
			"$timeout_bin" -k 5 60 "$compiler" build "$fixture" --stdlib "$stdlib" -O "$policy" \
			-o "$tmp/$policy-$mode.o" --force > "$tmp/object.log" 2>&1 || { cat "$tmp/object.log" >&2; exit 1; }
		"$objdump" -d --no-show-raw-insn --disassemble-symbols=_allocationRecursive "$tmp/$policy-$mode.o" |
			awk '$1 ~ /^[[:xdigit:]]+:$/ { print }' > "$tmp/$policy-$mode.code"
	done
	cmp "$tmp/$policy-stack.code" "$tmp/$policy-locals.code"
done
printf 'local allocation: recursion, C calls, GPR/SIMD pressure and conservative policies pass\n'
