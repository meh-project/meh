#!/bin/bash
# Usage: darwin_arm64_runtime_state_test.sh COMPILER STDLIB [LIBRARY_DIR]
set -euo pipefail
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
compiler=${1:?compiler executable required}
stdlib=${2:?standard library directory required}
library_dir=${3:-}
if [[ -n $library_dir ]]; then
	[[ -d $library_dir ]] || { printf 'Runtime library directory is missing: %s\n' "$library_dir" >&2; exit 1; }
	export DYLD_LIBRARY_PATH="$library_dir${DYLD_LIBRARY_PATH:+:$DYLD_LIBRARY_PATH}"
fi
compiler=$(cd "$(dirname "$compiler")" && pwd)/$(basename "$compiler")
stdlib=$(cd "$stdlib" && pwd)
root=$(cd "$(dirname "$0")/../.." && pwd)
. "$root/scripts/bench-lib.sh"
bench_require_root "$root"
timeout_bin=$(command -v gtimeout || command -v timeout)
tmp=$(mktemp -d /tmp/meh-runtime-state.XXXXXX)
cleanup() {
	status=$?
	if ((status == 0)); then rm -rf "$tmp"; else printf 'Runtime state artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
unset MEH_RUNTIME MEH_RUNTIME_LIB MEH_BACKEND MEH_BACKEND_OBJECT_ONLY MEH_LEAK
mkdir "$tmp/source"
mkdir "$tmp/query"
cat > "$tmp/query/main.meh" <<'MEH'
@inc runtime
fn main() { println("workers: {}", runtime.WorkerCount()) }
MEH
cat > "$tmp/source/main.meh" <<'MEH'
@inc runtime
fn main()
{
	runtime.DispatchPending()
	println("workers: {}", runtime.WorkerCount())
}
MEH
# Implementation helpers in a bare aggregate-ABI object must not introduce
# runtime identity/startup calls when the programme needs no runtime support.
if ! MEH_BACKEND= MEH_BACKEND_OBJECT_ONLY=1 MEH_CACHE_DIR="$tmp/cache-object" "$timeout_bin" -k 5 90 "$compiler" build "$MEH_BENCH_ROOT/darwin-arm64/compact_results_abi.meh" --stdlib "$stdlib" --force -o "$tmp/aggregate.o" > "$tmp/aggregate.build.log" 2>&1; then
	cat "$tmp/aggregate.build.log" >&2; exit 1
fi
/usr/bin/nm -u "$tmp/aggregate.o" > "$tmp/aggregate.undefined"
if grep -Fq '_mehfn.' "$tmp/aggregate.undefined"; then
	cat "$tmp/aggregate.undefined" >&2; printf 'Bare aggregate object acquired runtime dependencies\n' >&2; exit 1
fi
printf 'Runtime worker state: bare aggregate object passed\n'

if ! MEH_BACKEND= MEH_BACKEND_OBJECT_ONLY=1 MEH_CACHE_DIR="$tmp/cache-object" "$timeout_bin" -k 5 90 "$compiler" build "$tmp/source" --stdlib "$stdlib" --runtime full --force -o "$tmp/runtime.o" > "$tmp/runtime-object.build.log" 2>&1; then
	cat "$tmp/runtime-object.build.log" >&2; exit 1
fi
/usr/bin/nm -gU "$tmp/runtime.o" > "$tmp/runtime-object.defined"
/usr/bin/nm -u "$tmp/runtime.o" > "$tmp/runtime-object.undefined"
if grep -Fq '_mehfn.runtime.WorkerCount' "$tmp/runtime-object.defined" || grep -Fq '_var.coroWorkerTotal' "$tmp/runtime-object.defined"; then
	cat "$tmp/runtime-object.defined" >&2; printf 'External-runtime object emitted private scheduler state\n' >&2; exit 1
fi
if ! grep -Fq '_mehfn.WorkerCount' "$tmp/runtime-object.undefined"; then
	cat "$tmp/runtime-object.undefined" >&2; printf 'External-runtime object did not import the worker-count ABI\n' >&2; exit 1
fi
printf 'Runtime worker state: external object binding passed\n'
for symbol in MehRuntimeABI MehCompilerABI; do
	if ! grep -Fq "_mehfn.$symbol" "$tmp/runtime-object.undefined"; then
		cat "$tmp/runtime-object.undefined" >&2; printf 'External-runtime object omitted %s identity check\n' "$symbol" >&2; exit 1
	fi
done
printf 'Runtime worker state: external object identity imports passed\n'

# An ordinary public runtime call also needs identity checks in auto mode.
# Link the object to an independent provider so the rejection and its ordering
# are observable without relying on the installed runtime's identity values.
mkdir "$tmp/identity"
cat > "$tmp/identity/main.meh" <<'MEH'
@inc runtime
fn main() int64 { ret runtime.WorkerCount() }
MEH
if ! MEH_BACKEND= MEH_BACKEND_OBJECT_ONLY=1 MEH_CACHE_DIR="$tmp/cache-object" "$timeout_bin" -k 5 90 "$compiler" build "$tmp/identity" --stdlib "$stdlib" --force -o "$tmp/identity.o" > "$tmp/identity.build.log" 2>&1; then
	cat "$tmp/identity.build.log" >&2; exit 1
fi
cat > "$tmp/provider.c" <<'C'
#include <stdlib.h>
long runtime_abi(void) __asm__("_mehfn.MehRuntimeABI");
long runtime_abi(void) { return ABI_CASE == 0 ? 0 : 0x7fffffffffffffffL; }
long compiler_abi(void) __asm__("_mehfn.MehCompilerABI");
long compiler_abi(void) { return ABI_CASE == 2 ? 0x7fffffffffffffffL : 0; }
long runtime_diagnostics(void) __asm__("_mehfn.MehRuntimeDiagnostics");
long runtime_diagnostics(void) { return 0; }
void runtime_abort(void) __asm__("_mehfn.runtimeAbort");
void runtime_abort(void) { _Exit(86); }
void runtime_args(void) __asm__("_mehfn.runtimeSetArgs");
void runtime_args(void) { if (ABI_CASE != 2) _Exit(87); }
void runtime_env(void) __asm__("_mehfn.runtimeSetEnvironment");
void runtime_env(void) { if (ABI_CASE != 2) _Exit(87); }
long worker_count(void) __asm__("_mehfn.WorkerCount");
long worker_count(void) { return 8; }
void morestack(void) __asm__("_meh_morestack");
void morestack(void) { _Exit(88); }
C
for abi_case in 0 1 2; do
	if ! /usr/bin/clang -DABI_CASE="$abi_case" "$tmp/provider.c" "$tmp/identity.o" -o "$tmp/identity-$abi_case" > "$tmp/identity.link.log" 2>&1; then
		cat "$tmp/identity.link.log" >&2; exit 1
	fi
	if "$timeout_bin" -k 5 15 "$tmp/identity-$abi_case" > "$tmp/identity.stdout" 2> "$tmp/identity.stderr"; then status=0; else status=$?; fi
	expected_status=86
	case $abi_case in
		0) printf 'error: incompatible Meh runtime ABI\n' > "$tmp/identity.expected" ;;
		1) printf 'error: incompatible Meh shared ABI in runtime\n' > "$tmp/identity.expected" ;;
		2) expected_status=8; : > "$tmp/identity.expected" ;;
	esac
	if [[ $status != "$expected_status" || -s $tmp/identity.stdout ]]; then
		cat "$tmp/identity.stdout" "$tmp/identity.stderr" >&2; printf 'Object identity case %s: status %s, expected %s\n' "$abi_case" "$status" "$expected_status" >&2; exit 1
	fi
	cmp "$tmp/identity.expected" "$tmp/identity.stderr"
done
printf 'Runtime worker state: object identity rejection precedes initialisation; compatible provider passed\n'

for backend in darwin-arm64 llvm; do
	selected=''; if [[ $backend == llvm ]]; then selected=llvm; fi
	for linkage in external static embedded; do
	for runtime_mode in full auto; do
		flags=(--shared-runtime external)
		if [[ $linkage == static ]]; then flags=(--static-runtime --static-stdlib); fi
		if [[ $linkage == embedded ]]; then flags=(--shared-runtime embedded --static-stdlib); fi
		input="$tmp/source"; if [[ $runtime_mode == auto ]]; then input="$tmp/query"; fi
		output="$tmp/$backend-$linkage-$runtime_mode"
		if ! MEH_BACKEND="$selected" MEH_CACHE_DIR="$tmp/cache" "$timeout_bin" -k 5 180 "$compiler" build "$input" --stdlib "$stdlib" --runtime "$runtime_mode" --strip never --emit-asm --force "${flags[@]}" -o "$output" > "$output.build.log" 2>&1; then
			cat "$output.build.log" >&2; exit 1
		fi
		for workers in 1 8; do
			if ! MEHPROCS="$workers" "$timeout_bin" -k 5 15 "$output" > "$tmp/stdout" 2> "$tmp/stderr"; then cat "$tmp/stdout" "$tmp/stderr" >&2; exit 1; fi
			printf 'workers: %s\n' "$workers" > "$tmp/expected"
			cmp "$tmp/expected" "$tmp/stdout"
			if [[ -s $tmp/stderr ]]; then cat "$tmp/stderr" >&2; exit 1; fi
		done
		if [[ $backend == darwin-arm64 && $linkage == external ]]; then
			if grep -Fq '_mehfn.runtime.WorkerCount:' "$output.s" || grep -Fq '_var.coroWorkerTotal' "$output.s"; then
				printf 'External runtime consumer emitted private scheduler state\n' >&2; exit 1
			fi
		fi
		printf 'Runtime worker state: %s %s %s passed\n' "$backend" "$linkage" "$runtime_mode"
	done
	done
done
