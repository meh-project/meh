#!/usr/bin/env bash
set -euo pipefail
compiler=${1:?compiler path required}
stdlib=${2:?standard library path required}
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
. "$root/scripts/bench-lib.sh"
bench_require_root "$root"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-arm64-pipeline.XXXXXX")
cleanup() {
	status=$?
	if (( status == 0 )); then rm -rf "$tmp"; else printf 'pipeline test artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
timeout_bin=$(command -v gtimeout || command -v timeout)
objdump=$(sh "$root/scripts/llvm-tool.sh" llvm-objdump)
fixture="$root/tests/toolchain/fixtures/arm64_machine_pipeline.meh"
printf 'machine pipeline ok\n' > "$tmp/expected"
build() {
	if ! MEH_BACKEND= MEH_ARM64_PIPELINE=$1 MEH_CACHE_DIR="$tmp/cache" \
		"$timeout_bin" -k 5 180 "$compiler" build "$fixture" --stdlib "$stdlib" \
		--runtime full --static-runtime --static-stdlib --strip never -O "$2" -o "$3" --force > "$4" 2>&1; then
		cat "$4" >&2
		exit 1
	fi
}
for policy in balanced none debug; do
	for mode in legacy stack; do
		build "$mode" "$policy" "$tmp/$policy-$mode" "$tmp/$policy-$mode.log"
		"$timeout_bin" -k 5 10 "$tmp/$policy-$mode" > "$tmp/stdout" 2> "$tmp/stderr"
		cmp "$tmp/expected" "$tmp/stdout"
		[[ ! -s $tmp/stderr ]]
		MEH_BACKEND= MEH_ARM64_PIPELINE=$mode MEH_BACKEND_OBJECT_ONLY=1 MEH_CACHE_DIR="$tmp/cache" \
			"$timeout_bin" -k 5 60 "$compiler" build "$fixture" --stdlib "$stdlib" -O "$policy" \
			-o "$tmp/$policy-$mode.o" --force > "$tmp/object.log" 2>&1 || { cat "$tmp/object.log" >&2; exit 1; }
		"$objdump" -d --disassemble-symbols=_machineStackWork "$tmp/$policy-$mode.o" > "$tmp/disassembly"
		# A coroutine entry check has its own temporary 160-byte frame before
		# the function prologue. This fixture's final adjustment is its frame.
		awk '/sub[[:space:]]+sp, sp, #/ { frame=$NF } END { print frame }' "$tmp/disassembly" > "$tmp/$policy-$mode.frame"
		[[ -s $tmp/$policy-$mode.frame ]]
	done
	if [[ $policy == balanced ]]; then
		legacy=$(cat "$tmp/$policy-legacy.frame")
		stack=$(cat "$tmp/$policy-stack.frame")
		legacy=${legacy#\#}; stack=${stack#\#}
		(( stack < legacy )) || { printf 'frame did not shrink: %s -> %s\n' "$legacy" "$stack" >&2; exit 1; }
	else
		cmp "$tmp/$policy-legacy.frame" "$tmp/$policy-stack.frame"
	fi
done
build stack size "$tmp/size-stack" "$tmp/size-stack.log"
"$timeout_bin" -k 5 10 "$tmp/size-stack" > "$tmp/stdout" 2> "$tmp/stderr"
cmp "$tmp/expected" "$tmp/stdout"
[[ ! -s $tmp/stderr ]]
"$objdump" -d --disassemble-symbols=_machineSyncFrame "$tmp/size-stack" > "$tmp/disassembly"
rg -q 'stp[[:space:]]+x29, x30, \[sp' "$tmp/disassembly"
rg -q 'ldp[[:space:]]+x29, x30, \[sp' "$tmp/disassembly"
# The registered spawn/detach path clears handle homes with XZR. Those stores
# have a known footprint and must not prevent scratch-frame compaction.
for mode in legacy stack; do
	MEH_BACKEND= MEH_ARM64_PIPELINE=$mode MEH_BACKEND_OBJECT_ONLY=1 MEH_CACHE_DIR="$tmp/cache" \
		"$timeout_bin" -k 5 60 "$compiler" build "$MEH_BENCH_ROOT/coro/meh/fanout.meh" --stdlib "$stdlib" \
		-o "$tmp/fanout-$mode.o" --force > "$tmp/fanout-$mode.log" 2>&1 || { cat "$tmp/fanout-$mode.log" >&2; exit 1; }
	"$objdump" -d --no-show-raw-insn --disassemble-symbols=_Fanout "$tmp/fanout-$mode.o" > "$tmp/fanout-$mode.disassembly"
	awk '
		/subs[[:space:]]+x9, sp, #/ { print $5; exit }
		/mov[[:space:]]+x10, #/ { print $4; exit }
	' "$tmp/fanout-$mode.disassembly" > "$tmp/fanout-$mode.reserve"
done
legacy=$(cat "$tmp/fanout-legacy.reserve"); legacy=${legacy#\#}
stack=$(cat "$tmp/fanout-stack.reserve"); stack=${stack#\#}
[[ -n $legacy && -n $stack ]]
(( stack < legacy )) || { printf 'fanout reserve did not shrink: %s -> %s\n' "$legacy" "$stack" >&2; exit 1; }
# An invalid internal selector must not reuse an existing output from cache.
if MEH_BACKEND= MEH_ARM64_PIPELINE=invalid MEH_CACHE_DIR="$tmp/cache" \
	"$timeout_bin" -k 5 30 "$compiler" build "$fixture" --stdlib "$stdlib" \
	--static-runtime --static-stdlib -o "$tmp/balanced-stack" > "$tmp/invalid.log" 2>&1; then
	printf 'invalid pipeline selector was accepted\n' >&2
	exit 1
fi
rg -q 'unknown MEH_ARM64_PIPELINE' "$tmp/invalid.log" || { cat "$tmp/invalid.log" >&2; exit 1; }
printf 'machine pipeline: runtime parity, smaller frames, conservative policies and selector rejection pass\n'
