#!/usr/bin/env bash
set -euo pipefail
compiler=${1:?compiler path required}
stdlib=${2:?standard library path required}
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
root="$(cd "$(dirname "$0")/../.." && pwd)"
compiler="$(cd "$(dirname "$compiler")" && pwd)/$(basename "$compiler")"
stdlib="$(cd "$stdlib" && pwd)"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-arm64-coro-arguments.XXXXXX")
cleanup() {
	status=$?
	if (( status == 0 )); then rm -rf "$tmp"; else printf 'coroutine argument test artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
timeout_bin=$(command -v gtimeout || command -v timeout)
objdump=$(sh "$root/scripts/llvm-tool.sh" llvm-objdump)
unset MEH_RUNTIME MEH_RUNTIME_LIB MEH_BACKEND_OBJECT_ONLY MEH_PROFILE_OUTPUT
unset MEH_CORO_STATS MEH_MEMORY_STATS MEH_STACK_SIZE MEH_STACK_LIMIT
export MEH_ARM64_PIPELINE=neon MEH_CACHE_DIR="$tmp/cache"
printf 'five arguments ok\n' > "$tmp/arguments.expected"
printf 'floating coroutine edges ok\n' > "$tmp/float.expected"
printf 'nested five arguments ok\n' > "$tmp/nested.expected"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/leaks.expected"
build() {
	local fixture="$1" binary="$2" mode="$3" backend="$4"
	shift 4
	if ! MEH_BACKEND="$backend" MEH_ARM64_CORO_ARGS="$mode" "$timeout_bin" -k 5 180 "$compiler" \
		build "$fixture" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib \
		-Obalanced -o "$binary" "$@" > "$binary.build.log" 2>&1; then
		cat "$binary.build.log" >&2; exit 1
	fi
}
run() {
	local binary="$1" expected="$2" procs="$3" label="$4" secrecy="$5" arena="$6" size="$7" trace="$8"
	if ! MEHPROCS="$procs" MEH_LEAK=1 MEH_CORO_SECRECY="$secrecy" MEH_ARENA="$arena" MEH_ARENA_SIZE="$size" \
		MEH_CORO_TRACE_OUTPUT="$trace" MEH_CORO_TRACE_MAX_EVENTS=20000 MEH_CORO_TRACE_SAMPLE_RATE=1 \
		"$timeout_bin" -k 5 45 "$binary" > "$label.stdout" 2> "$label.stderr"; then
		cat "$label.stdout" "$label.stderr" >&2; exit 1
	fi
	cmp "$expected" "$label.stdout"
	cmp "$tmp/leaks.expected" "$label.stderr"
	if [[ -n $trace ]]; then
		rg -q '^MEHCOROTRACE 3$' "$trace"
		awk '$1=="dropped" && $2!=0 {exit 1} $1=="event" {events++} END {if(!events) exit 1}' "$trace"
	fi
}
fixture="$root/tests/toolchain/fixtures/arm64_coroutine_arguments.meh"
for variant in packed inline-five llvm; do
	backend=; mode="$variant"
	if [[ $variant == llvm ]]; then backend=llvm; mode=packed; fi
	build "$fixture" "$tmp/arguments-$variant" "$mode" "$backend" --force
	for procs in 1 2 4 10; do
		for secrecy in ordinary clear; do
			run "$tmp/arguments-$variant" "$tmp/arguments.expected" "$procs" "$tmp/arguments-$variant-$procs-$secrecy" "$secrecy" 1 1536 ''
		done
	done
	if [[ $variant != llvm ]]; then
		MEH_BACKEND_OBJECT_ONLY=1 build "$fixture" "$tmp/$variant.o" "$mode" '' --force
		"$objdump" -dr "$tmp/$variant.o" > "$tmp/$variant.disassembly"
	fi
	build "$root/tests/toolchain/fixtures/arm64_coroutine_float_arguments.meh" "$tmp/float-$variant" "$mode" "$backend" --force
	for procs in 1 4 10; do
		run "$tmp/float-$variant" "$tmp/float.expected" "$procs" "$tmp/float-$variant-$procs" clear 1 1536 "$tmp/float-$variant-$procs.trace"
	done
	build "$root/tests/toolchain/fixtures/arm64_coroutine_nested_arguments.meh" "$tmp/nested-$variant" "$mode" "$backend" --force
	for procs in 1 2 4 10; do
		for arena in default private small; do
			enabled=1; size=1536
			if [[ $arena == private ]]; then enabled=0; fi
			if [[ $arena == small ]]; then size=1280; fi
			run "$tmp/nested-$variant" "$tmp/nested.expected" "$procs" "$tmp/nested-$variant-$procs-$arena" clear "$enabled" "$size" ''
		done
	done
done
! rg -q 'mehfn.spawnRaw5' "$tmp/packed.disassembly"
rg -q 'mehfn.spawnRaw5' "$tmp/inline-five.disassembly"
rg -q 'ldur[[:space:]]+x[0-7], \[x11, #-0x28\]' "$tmp/inline-five.disassembly"
rg -q 'ldur[[:space:]]+d[0-7], \[x11, #-0x28\]' "$tmp/inline-five.disassembly"
rg -q 'stur[[:space:]]+xzr, \[x11, #-0x28\]' "$tmp/inline-five.disassembly"
# The managed five-argument call must retain the existing packed entry point.
rg -q 'ARM64_RELOC_BRANCH26[[:space:]]+_mehfn.spawn$' "$tmp/inline-five.disassembly"
# The selector changes caller artefact identities while sharing the LLVM runtime.
build "$fixture" "$tmp/cache-switch" packed '' --force
build "$fixture" "$tmp/cache-switch" inline-five ''
! rg -q 'up to date \(cached\)' "$tmp/cache-switch.build.log"
build "$fixture" "$tmp/cache-switch" inline-five ''
rg -q 'up to date \(cached\)' "$tmp/cache-switch.build.log"
echo 'darwin_arm64_coroutine_arguments_test: 69 argument/FP/cancellation/reuse/stack/trace runs pass with zero leaks; raw5 lowering, managed fallback and selector cache verified'
