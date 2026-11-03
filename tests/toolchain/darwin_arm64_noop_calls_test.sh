#!/usr/bin/env bash
set -euo pipefail
compiler=${1:?compiler path required}
stdlib=${2:?standard library path required}
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
root=$(cd "$(dirname "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-noop-calls.XXXXXX")
cleanup() {
	status=$?
	if (( status == 0 )); then rm -rf "$tmp"; else printf 'Noop call artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
timeout_bin=$(command -v gtimeout || command -v timeout)
objdump=$(sh "$root/scripts/llvm-tool.sh" llvm-objdump)
fixture="$root/tests/toolchain/fixtures/arm64_noop_calls.meh"
export MEH_CACHE_DIR="$tmp/cache"
build() {
	if ! "$timeout_bin" -k 5 180 "$compiler" build "$fixture" --stdlib "$stdlib" \
		--runtime full --static-runtime --static-stdlib -Obalanced --force "$@" > "$tmp/build.log" 2>&1; then
		cat "$tmp/build.log" >&2; exit 1
	fi
}
for backend in '' llvm; do
	MEH_BACKEND=$backend build -o "$tmp/app"
	for workers in 1 4; do
		MEHPROCS=$workers MEH_LEAK=1 "$timeout_bin" -k 5 30 "$tmp/app" > "$tmp/stdout" 2> "$tmp/stderr"
		printf 'runtime noop calls ok\n' | cmp - "$tmp/stdout"
		printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' | cmp - "$tmp/stderr"
	done
done
MEH_ARM64_PIPELINE=stack MEH_BACKEND= MEH_BACKEND_OBJECT_ONLY=1 build -o "$tmp/parameters.o"
"$objdump" -dr --disassemble-symbols=_noopParameterForward "$tmp/parameters.o" > "$tmp/parameters.dis"
awk '/sub[[:space:]]+sp, sp, #/ { body=""; active=1 } active { body=body $0 "\n" } END { printf "%s", body }' \
	"$tmp/parameters.dis" > "$tmp/parameters.body.dis"
if rg -q 'ldr[[:space:]]+x0, \[sp' "$tmp/parameters.body.dis"; then
	cat "$tmp/parameters.body.dis" >&2; echo 'incoming parameter homes were reloaded before any clobber' >&2; exit 1
fi
for mode in ordinary debug profile; do
	flags=()
	case $mode in debug) flags=(--debug-info) ;; profile) flags=(--profile-symbols) ;; esac
	MEH_BACKEND= MEH_BACKEND_OBJECT_ONLY=1 build -o "$tmp/$mode.o" ${flags[@]+"${flags[@]}"}
	"$objdump" -dr --disassemble-symbols=_invokeEmpty "$tmp/$mode.o" > "$tmp/$mode.dis"
	if [[ $mode == ordinary ]]; then
		"$objdump" -dr --disassemble-symbols=_noopSimpleRight "$tmp/$mode.o" > "$tmp/$mode.simple.dis"
		if rg -q '[[:space:]]cset[[:space:]]' "$tmp/$mode.simple.dis"; then cat "$tmp/$mode.simple.dis" >&2; exit 1; fi
		if rg -q 'ARM64_RELOC_BRANCH26[[:space:]]+_noop(Disabled|Early)' "$tmp/$mode.dis"; then
			cat "$tmp/$mode.dis" >&2; exit 1
		fi
	else
		rg -q 'ARM64_RELOC_BRANCH26[[:space:]]+_noopDisabled' "$tmp/$mode.dis"
		rg -q 'ARM64_RELOC_BRANCH26[[:space:]]+_noopEarly' "$tmp/$mode.dis"
	fi
	if [[ $mode != ordinary ]]; then rg -q 'ARM64_RELOC_BRANCH26[[:space:]]+_noopArgument' "$tmp/$mode.dis"; fi
	"$objdump" -dr --disassemble-symbols=_noopInlineCaller "$tmp/$mode.o" > "$tmp/$mode.inline.dis"
	"$objdump" -dr --disassemble-symbols=_noopBooleanCaller "$tmp/$mode.o" > "$tmp/$mode.boolean.dis"
	if [[ $mode == ordinary ]]; then
		if rg -q 'ARM64_RELOC_BRANCH26[[:space:]]+_noopAtomicSimple' "$tmp/$mode.inline.dis"; then cat "$tmp/$mode.inline.dis" >&2; exit 1; fi
		if rg -q 'ARM64_RELOC_BRANCH26[[:space:]]+_noopBooleanResult' "$tmp/$mode.boolean.dis"; then cat "$tmp/$mode.boolean.dis" >&2; exit 1; fi
	else
		rg -q 'ARM64_RELOC_BRANCH26[[:space:]]+_noopAtomicSimple' "$tmp/$mode.inline.dis"
		rg -q 'ARM64_RELOC_BRANCH26[[:space:]]+_noopBooleanResult' "$tmp/$mode.boolean.dis"
	fi
	"$objdump" -dr --disassemble-symbols=_noopEntryGuarded "$tmp/$mode.o" > "$tmp/$mode.entry.dis"
	awk '/^[[:space:]]*[0-9a-f]+:/ { print; exit }' "$tmp/$mode.entry.dis" > "$tmp/$mode.entry.first"
	if [[ $mode == ordinary ]]; then
		rg -q 'cbnz[[:space:]]+x0,' "$tmp/$mode.entry.first"
	else
		rg -q 'cbz[[:space:]]+x28,' "$tmp/$mode.entry.first"
	fi
	"$objdump" -dr --disassemble-symbols=_noopEntryManaged "$tmp/$mode.o" > "$tmp/$mode.managed.dis"
	awk '/^[[:space:]]*[0-9a-f]+:/ { print; exit }' "$tmp/$mode.managed.dis" | rg -q 'cbz[[:space:]]+x28,'
	"$objdump" -dr --disassemble-symbols=_noopHardwareHomes "$tmp/$mode.o" > "$tmp/$mode.hardware.dis"
	if [[ $mode == ordinary ]]; then
		rg -q 'mov[[:space:]]+x(14|15|16|17),' "$tmp/$mode.hardware.dis"
		rg -q 'ARM64_RELOC_BRANCH26[[:space:]]+_noopHardwareBarrier' "$tmp/$mode.hardware.dis"
		if rg -q 'str[[:space:]]+x(19|2[0-7]),' "$tmp/$mode.hardware.dis"; then cat "$tmp/$mode.hardware.dis" >&2; exit 1; fi
	fi
done
"$objdump" -dr --disassemble-symbols=_invokeFallback "$tmp/ordinary.o" > "$tmp/fallback.dis"
rg -q 'ARM64_RELOC_BRANCH26[[:space:]]+_noopConditional' "$tmp/fallback.dis"
rg -q 'ARM64_RELOC_BRANCH26[[:space:]]+_noopManaged' "$tmp/fallback.dis"
printf 'Runtime noop calls: side effects, managed/conditional and debug/profile fallbacks pass\n'
