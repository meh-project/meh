#!/usr/bin/env bash
set -euo pipefail
compiler=${1:?compiler path required}
stdlib=${2:?standard library path required}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=$(CDPATH= cd -- "$(dirname -- "$compiler")" && pwd)/$(basename "$compiler")
stdlib=$(CDPATH= cd -- "$stdlib" && pwd)
source="$stdlib/runtime/coro_arena.meh"
timeout_bin=$(command -v gtimeout || command -v timeout)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-arena-batch.XXXXXX")
cleanup() {
	status=$?
	if ((status == 0)); then rm -rf "$tmp"; else printf 'arena batch artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
extract() {
	awk -v name="$1" '
		index($0,"fn " name "(")==1 {copying=1}
		copying {
			print
			line=$0; depth+=gsub(/\{/,"",line); line=$0; depth-=gsub(/\}/,"",line)
			if (index($0,"{")>0) opened=1
			if (opened && depth==0) {done=1; exit}
		}
		END {if(!done) exit 1}
	' "$source"
}
{
	awk '/^fn coroArenaPack\(/ {exit} /^const coroArenaDefaultSize/ {copying=1} copying {print}' "$source"
	for function in coroArenaPack coroArenaGrow coroArenaClassInfo; do extract "$function"; done
	cat "$root/tests/toolchain/fixtures/coro_arena_batch_reference.meh"
	extract coroArenaRawTake | sed 's/^fn coroArenaRawTake(/fn candidateTake(/'
	cat "$root/tests/toolchain/fixtures/coro_arena_batch_support.meh"
} | sed -e 's/coroArena/probeArena/g' -e 's/coroLock/probeLock/g' -e 's/coroMem/probeMem/g' \
	-e 's/meh_native_page_size/mock_page_size/g' | awk '/^fn / {print "@unsafe"} {print}' > "$tmp/main.meh"
# The extracted copy has separate names: it must not shadow the runtime that
# executes the test. Only allocation/commit/lock/page hooks are mocked.
unset MEH_RUNTIME MEH_RUNTIME_LIB MEH_BACKEND MEH_BACKEND_OBJECT_ONLY MEH_LEAK MEH_CORO_STATS
unset MEH_PROFILE_OUTPUT MEH_CORO_TRACE_OUTPUT MEH_ARENA MEH_ARENA_SIZE MEH_STACK_SIZE MEH_STACK_LIMIT
pipeline=''
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) pipeline=neon ;; esac
for backend in native llvm; do
	selected=''; if [[ $backend == llvm ]]; then selected=llvm; fi
	if ! MEH_BACKEND=$selected MEH_ARM64_PIPELINE=$pipeline MEH_CACHE_DIR="$tmp/cache" "$timeout_bin" -k 5 180 \
		"$compiler" build "$tmp/main.meh" --stdlib "$stdlib" --runtime full \
		--static-runtime --static-stdlib -Obalanced --force -o "$tmp/$backend" > "$tmp/$backend.build.log" 2>&1; then
		cat "$tmp/$backend.build.log" >&2; exit 1
	fi
	if ! MEH_LEAK=1 "$timeout_bin" -k 5 90 "$tmp/$backend" > "$tmp/$backend.stdout" 2> "$tmp/$backend.stderr"; then
		cat "$tmp/$backend.stdout" "$tmp/$backend.stderr" >&2; exit 1
	fi
	rg -q '^arena differential cases 201744 ' "$tmp/$backend.stdout"
	printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/leaks.expected"
	cmp "$tmp/leaks.expected" "$tmp/$backend.stderr"
done
cmp "$tmp/native.stdout" "$tmp/llvm.stdout"
cat "$tmp/native.stdout"
echo 'arena batch differential: native/LLVM parity and zero leaks'
