#!/bin/bash
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
[[ $(uname -s) == Darwin && $(uname -m) == arm64 ]] || exit 0
source=${1:-$root/stdlib/runtime/asm/context_darwin_arm64.s}
timeout=$(command -v gtimeout || command -v timeout)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-entry-registers.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
fail() { echo "darwin_arm64_entry_registers_test: $*" >&2; exit 1; }
# Link the actual boundary routines to small Meh-body stand-ins. This isolates
# the native ABI from scheduler behaviour and requires no compiler bootstrap.
awk '
/^\.globl / { emit = ($2 == "_meh_coro_worker_thread_entry" ||
    $2 == "_meh_runtime_entry_adapter" || $2 == "_meh_runtime_main" ||
    $2 == "_meh_runtime_main_simple") }
emit { print }
' "$source" > "$tmp/entry.s"
cat >> "$tmp/entry.s" <<'ASM'
.text
.globl _mehfn.runtimeStartup
_mehfn.runtimeStartup:
	cbnz x28, Lbad
	ret
.globl _mehfn.coroRuntimeMain
_mehfn.coroRuntimeMain:
	cbnz x28, Lbad
	adrp x9, _entry_callback@PAGE
	add x9, x9, _entry_callback@PAGEOFF
	cmp x0, x9
	b.ne Lbad
	adrp x9, _meh_runtime_entry_adapter@PAGE
	add x9, x9, _meh_runtime_entry_adapter@PAGEOFF
	cmp x1, x9
	b.ne Lbad
	ret
.globl _mehfn.coroNativeWorkerThread
_mehfn.coroNativeWorkerThread:
	cbnz x28, Lbad
	cmp x0, #123
	b.ne Lbad
	mov x0, #42
	ret
.globl _entry_callback
_entry_callback:
	cbnz x28, Lbad
	mov x0, #23
	ret
Lbad:
	brk #1
.globl _entry_probe
_entry_probe:
	sub sp, sp, #192
	stp x29, x30, [sp, #176]
	add x29, sp, #176
	str x2, [sp, #160]
	mov x16, x0
	mov x0, x1
ASM
for ((r=19; r<=28; r++)); do
	printf '\tstr x%d, [sp, #%d]\n\tmov x%d, #%d\n\tmovk x%d, #0xabcd, lsl #48\n' "$r" "$(((r-19)*8))" "$r" "$((0xbe00+r))" "$r" >> "$tmp/entry.s"
done
for ((r=8; r<=15; r++)); do
	printf '\tstr d%d, [sp, #%d]\n\tmov x9, #%d\n\tmovk x9, #0x4321, lsl #48\n\tfmov d%d, x9\n' "$r" "$((80+(r-8)*8))" "$((0xce00+r))" "$r" >> "$tmp/entry.s"
done
cat >> "$tmp/entry.s" <<'ASM'
	blr x16
	ldr x9, [sp, #160]
	cbz x9, Lregisters
	cmp x0, x9
	b.ne Lfail
Lregisters:
ASM
for ((r=19; r<=28; r++)); do
	printf '\tmov x9, #%d\n\tmovk x9, #0xabcd, lsl #48\n\tcmp x%d, x9\n\tb.ne Lfail\n' "$((0xbe00+r))" "$r" >> "$tmp/entry.s"
done
for ((r=8; r<=15; r++)); do
	printf '\tmov x9, #%d\n\tmovk x9, #0x4321, lsl #48\n\tfmov x10, d%d\n\tcmp x10, x9\n\tb.ne Lfail\n' "$((0xce00+r))" "$r" >> "$tmp/entry.s"
done
cat >> "$tmp/entry.s" <<'ASM'
	add x9, sp, #176
	cmp x29, x9
	b.ne Lfail
	mov x0, #0
	b Lrestore
Lfail:
	mov x0, #1
Lrestore:
ASM
for ((r=19; r<=28; r++)); do
	printf '\tldr x%d, [sp, #%d]\n' "$r" "$(((r-19)*8))" >> "$tmp/entry.s"
done
for ((r=8; r<=15; r++)); do
	printf '\tldr d%d, [sp, #%d]\n' "$r" "$((80+(r-8)*8))" >> "$tmp/entry.s"
done
cat >> "$tmp/entry.s" <<'ASM'
	ldp x29, x30, [sp, #176]
	add sp, sp, #192
	ret
ASM
cat > "$tmp/main.c" <<'C'
#include <stdint.h>
#include <stdio.h>
extern void meh_runtime_main(void);
extern void meh_runtime_main_simple(void);
extern void meh_coro_worker_thread_entry(void);
extern void entry_callback(void);
extern int entry_probe(void (*entry)(void), uintptr_t argument, uintptr_t result);
int main(void)
{
	int failed = 0;
	if (entry_probe(meh_runtime_main, (uintptr_t)entry_callback, 0)) {
		fputs("runtime main changed preserved registers\n", stderr); failed = 1;
	}
	if (entry_probe(meh_runtime_main_simple, (uintptr_t)entry_callback, 23)) {
		fputs("simple main changed preserved registers or result\n", stderr); failed = 1;
	}
	if (entry_probe(meh_coro_worker_thread_entry, 123, 42)) {
		fputs("worker entry changed preserved registers or result\n", stderr); failed = 1;
	}
	return failed;
}
C
if ! "$timeout" -k 2 30 clang "$tmp/main.c" "$tmp/entry.s" -o "$tmp/probe" > "$tmp/build.log" 2>&1; then
	cat "$tmp/build.log" >&2; fail 'could not build native entry probe'
fi
if ! "$timeout" -k 2 10 "$tmp/probe" > "$tmp/stdout" 2> "$tmp/stderr"; then
	cat "$tmp/stdout" "$tmp/stderr" >&2; fail 'native entry probe failed'
fi
[[ ! -s "$tmp/stdout" && ! -s "$tmp/stderr" ]] || fail 'unexpected probe output'
echo 'Darwin arm64 entries preserve x19-x29 and d8-d15, clear foreign x28 and retain results'
