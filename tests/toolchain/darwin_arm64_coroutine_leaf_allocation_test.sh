#!/usr/bin/env bash
set -euo pipefail
compiler=${1:?compiler path required}
stdlib=${2:?standard library path required}
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-arm64-coro-leaf.XXXXXX")
cleanup() {
	status=$?
	if (( status == 0 )); then rm -rf "$tmp"; else printf 'coroutine leaf artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
timeout_bin=$(command -v gtimeout || command -v timeout)
objdump=$(sh "$root/scripts/llvm-tool.sh" llvm-objdump)
fixture="$root/tests/toolchain/fixtures/arm64_coroutine_leaf_allocation.meh"
printf 'coroutine leaf allocation ok\n' > "$tmp/expected"
for mode in stack locals neon llvm; do
	backend=''; pipeline=$mode
	if [[ $mode == llvm ]]; then backend=llvm; pipeline=stack; fi
	MEH_BACKEND=$backend MEH_ARM64_PIPELINE=$pipeline MEH_CACHE_DIR="$tmp/cache" \
		"$timeout_bin" -k 5 180 "$compiler" build "$fixture" --stdlib "$stdlib" \
		--runtime full --static-runtime --static-stdlib -Obalanced -o "$tmp/$mode" --force \
		> "$tmp/$mode.log" 2>&1 || { cat "$tmp/$mode.log" >&2; exit 1; }
	for procs in 1 2 4 10; do
		for arena in 0 1; do
			MEHPROCS=$procs MEH_ARENA=$arena MEH_ARENA_SIZE=1280 MEH_LEAK=1 \
				"$timeout_bin" -k 5 30 "$tmp/$mode" > "$tmp/stdout" 2> "$tmp/stderr"
			cmp "$tmp/expected" "$tmp/stdout"
			rg -q '^meh leak report: 0 object\(s\) never freed \(0 bytes total\)$' "$tmp/stderr"
		done
	done
	if [[ $mode == llvm ]]; then continue; fi
	MEH_BACKEND= MEH_ARM64_PIPELINE=$mode MEH_BACKEND_OBJECT_ONLY=1 MEH_CACHE_DIR="$tmp/cache" \
		"$timeout_bin" -k 5 60 "$compiler" build "$fixture" --stdlib "$stdlib" -Obalanced \
		-o "$tmp/$mode.o" --force > "$tmp/object.log" 2>&1 || { cat "$tmp/object.log" >&2; exit 1; }
	"$objdump" -d --no-show-raw-insn "$tmp/$mode.o" > "$tmp/$mode.disassembly"
	for function in coroutineLeafInteger coroutineLeafFloat coroutineCallFloat coroutineCallRecursive; do
		awk -v symbol="_$function" '
			$2 == ("<" symbol ">:") { copying=1; print; next }
			copying && $2 ~ /^<_/ { exit }
			copying { print }
		' "$tmp/$mode.disassembly" > "$tmp/$mode-$function.disassembly"
		[[ -s $tmp/$mode-$function.disassembly ]]
	done
	if [[ $mode != stack ]]; then
		rg -q 'str[[:space:]]+x19,' "$tmp/$mode-coroutineLeafInteger.disassembly"
		rg -q 'ldr[[:space:]]+x19,' "$tmp/$mode-coroutineLeafInteger.disassembly"
		rg -q 'str[[:space:]]+d8,' "$tmp/$mode-coroutineLeafFloat.disassembly"
		rg -q 'ldr[[:space:]]+d8,' "$tmp/$mode-coroutineLeafFloat.disassembly"
		for function in coroutineLeafInteger coroutineLeafFloat; do
			code="$tmp/$mode-$function.disassembly"
			reserve=$(awk '
				$2 == "subs" && $3 == "x9," && $4 == "sp," {sub(/^#/, "", $5); print $5; exit}
				$2 == "mov" && $3 == "x10," {sub(/^#/, "", $4); print $4; exit}
			' "$code")
			frame=$(awk '
				$2 == "sub" && $3 == "sp," && $4 == "sp," {frame=$5; sub(/^#/, "", frame)}
				$2 == "str" && $3 == "x29," {print frame; exit}
			' "$code")
			[[ -n $reserve && -n $frame ]]
			# The entry guard must use the allocated frame plus the runtime's
			# 768-byte call headroom, rather than the pre-allocation frame.
			(( reserve == frame + 768 ))
		done
	fi
	for function in coroutineCallFloat coroutineCallRecursive; do
		if rg -q '(str|ldr)[[:space:]]+(x19|d8),' "$tmp/$mode-$function.disassembly"; then
			echo "call-capable function unexpectedly allocated: $function" >&2; exit 1
		fi
	done
done
printf 'coroutine leaf allocation: GPR/SIMD, call fallbacks and small arenas pass\n'
