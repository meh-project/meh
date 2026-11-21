#!/usr/bin/env bash
set -euo pipefail
compiler=${1:?compiler path required}
stdlib=${2:?standard library path required}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-cpu-policy.XXXXXX")
cleanup() {
	status=$?
	if (( status == 0 )); then rm -rf "$tmp"; else printf 'CPU policy artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
timeout_bin=$(command -v gtimeout || command -v timeout)
printf 'fn main() { println(42) }\n' > "$tmp/main.meh"
reject() {
	if MEH_CACHE_DIR="$tmp/cache" "$timeout_bin" -k 5 30 "$compiler" build "$tmp/main.meh" \
		--stdlib "$stdlib" -o "$tmp/program" "$@" > "$tmp/rejected.log" 2>&1; then
		printf 'unsupported CPU selection accepted\n' >&2; exit 1
	fi
}
reject --cpu=cortex-a76 --target=darwin/x86_64
rg -q "CPU 'cortex-a76' requires an ARM64 target" "$tmp/rejected.log"
reject --cpu=unknown
rg -q 'cpu|CPU' "$tmp/rejected.log"
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
for backend in '' llvm; do
	for cpu in generic cortex-a76; do
		# A single output/cache exercises invalidation between CPU selections.
		if ! MEH_BACKEND=$backend MEH_CACHE_DIR="$tmp/cache" "$timeout_bin" -k 5 180 "$compiler" build "$tmp/main.meh" \
			--stdlib "$stdlib" --static-runtime --static-stdlib --cpu="$cpu" --verbose \
			-o "$tmp/program" > "$tmp/build.log" 2>&1; then
			cat "$tmp/build.log" >&2; exit 1
		fi
		if rg -q "BUILD $tmp/program: up to date" "$tmp/build.log"; then
			printf 'CPU/backend switch reused stale output\n' >&2; exit 1
		fi
		# This hosted fixture has no assembly assets. The native producer emits
		# its own instructions while the LLVM producer passes the CPU to llc.
		if [[ $backend == llvm && $cpu == cortex-a76 ]]; then rg -q -- '-mcpu=cortex-a76' "$tmp/build.log"; fi
		"$tmp/program" > "$tmp/output"
		[[ $(cat "$tmp/output") == 42 ]]
		# Rebuilding without force must reuse this CPU's artefact.
		MEH_BACKEND=$backend MEH_CACHE_DIR="$tmp/cache" "$timeout_bin" -k 5 30 "$compiler" build "$tmp/main.meh" \
			--stdlib "$stdlib" --static-runtime --static-stdlib --cpu="$cpu" \
			-o "$tmp/program" > "$tmp/cache.log" 2>&1 || { cat "$tmp/cache.log" >&2; exit 1; }
		rg -q 'cached' "$tmp/cache.log"
	done
done
printf 'CPU selection: diagnostics, direct/LLVM execution and cache reuse pass\n'
