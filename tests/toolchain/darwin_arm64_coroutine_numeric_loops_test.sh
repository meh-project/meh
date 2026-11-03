#!/usr/bin/env bash
set -euo pipefail
compiler=${1:?compiler path required}
stdlib=${2:?standard library path required}
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-arm64-coro-numeric.XXXXXX")
cleanup() {
	status=$?
	if ((status == 0)); then rm -rf "$tmp"; else printf 'coroutine numeric artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
timeout_bin=$(command -v gtimeout || command -v timeout)
objdump=$(sh "$root/scripts/llvm-tool.sh" llvm-objdump)
export MEH_CACHE_DIR="$tmp/cache"
unset MEH_RUNTIME MEH_RUNTIME_LIB MEH_BACKEND_OBJECT_ONLY MEH_PROFILE_OUTPUT
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected-leaks"
for mode in legacy stack locals neon llvm; do
	backend=; pipeline=$mode
	if [[ $mode == llvm ]]; then backend=llvm; pipeline=stack; fi
	for fixture in numeric_loops float_edges; do
		source="$root/tests/toolchain/fixtures/arm64_coroutine_$fixture.meh"
		binary="$tmp/$mode-$fixture"
		if ! MEH_BACKEND=$backend MEH_ARM64_PIPELINE=$pipeline "$timeout_bin" -k 5 180 \
			"$compiler" build "$source" --stdlib "$stdlib" --runtime full --static-runtime \
			--static-stdlib -Obalanced --force -o "$binary" > "$binary.build.log" 2>&1; then
			cat "$binary.build.log" >&2; exit 1
		fi
		if [[ $fixture == numeric_loops ]]; then printf 'coroutine loop cache ok\n' > "$tmp/expected"
		else printf 'cached FP edge cases ok\n' > "$tmp/expected"; fi
		for procs in 1 2 4 10; do
			for arena in 0 1; do
				if ! MEHPROCS=$procs MEH_ARENA=$arena MEH_ARENA_SIZE=1280 MEH_LEAK=1 \
					"$timeout_bin" -k 5 30 "$binary" > "$tmp/stdout" 2> "$tmp/stderr"; then
					cat "$tmp/stdout" "$tmp/stderr" >&2; exit 1
				fi
				cmp "$tmp/expected" "$tmp/stdout"
				cmp "$tmp/expected-leaks" "$tmp/stderr"
			done
		done
	done
	if [[ $mode != locals && $mode != neon ]]; then continue; fi
	if ! MEH_BACKEND= MEH_ARM64_PIPELINE=$mode MEH_BACKEND_OBJECT_ONLY=1 \
		"$timeout_bin" -k 5 60 "$compiler" build \
		"$root/tests/toolchain/fixtures/arm64_coroutine_numeric_loops.meh" \
		--stdlib "$stdlib" -Obalanced --force -o "$tmp/$mode.o" > "$tmp/object.log" 2>&1; then
		cat "$tmp/object.log" >&2; exit 1
	fi
	"$objdump" -d --no-show-raw-insn "$tmp/$mode.o" > "$tmp/$mode.disassembly"
	awk '$2=="<_orderedLoop>:" {copying=1;print;next} copying && $2~/^<_/ {exit} copying {print}' \
		"$tmp/$mode.disassembly" > "$tmp/$mode-ordered.disassembly"
	[[ -s $tmp/$mode-ordered.disassembly ]]
	rg -q 'fadd[[:space:]]+d16, d16, d17' "$tmp/$mode-ordered.disassembly"
	rg -q 'fadd[[:space:]]+d17, d17, d1' "$tmp/$mode-ordered.disassembly"
done
printf 'coroutine numeric loops: 80 worker/arena/pipeline checks and in-place FP lowering pass\n'
