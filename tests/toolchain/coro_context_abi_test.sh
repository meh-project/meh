#!/bin/sh
set -eu

root="$(cd "$(dirname "$0")/../.." && pwd)"

fail()
{
	echo "coro_context_abi_test: $*" >&2
	exit 1
}

context="$root/stdlib/runtime/coro_context.meh"
bridge="$root/stdlib/runtime/context_bridge.meh"
exec_source="$root/stdlib/runtime/coro_exec.meh"
declaration="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime_context.inc"
syscall="$root/stdlib/runtime/syscall_linux_x86_64.meh"
assembly="$root/stdlib/runtime/asm/context_linux_x86_64.s"

grep -Eq 'extern fn meh_ctx_prepare\(ctx:uint64, coro:uint64, top:uint64, bootstrap:uint64,[[:space:]]*$' \
	"$context" || fail "Meh context declaration is not five-argument"
grep -q $'\tstackLimit:uint64)' "$context" \
	|| fail "Meh context declaration has no stack-limit argument"
grep -Eq 'meh_ctx_prepare\(exec, coro, top, bootstrap, stackLimit\)' \
	"$exec_source" || fail "fresh context call does not pass stack limit"
grep -q 'extern fn meh_ctx_restore(to:uint64)' "$context" \
	|| fail "Meh context declaration has no restore primitive"
grep -Eq 'uintptr_t bootstrap, uintptr_t stack_limit\);' "$declaration" \
	|| fail "C++ context declaration is not five-argument"
grep -q 'static_assert(sizeof(meh_ctx) == 72' "$declaration" \
	|| fail "Linux C++ context ABI is not 72 bytes"
grep -q 'const CoroExecSize:int64 = 136' "$syscall" \
	|| fail "Linux execution sidecar size was not expanded"
grep -q 'const CoroExecStackOffset:int64 = 72' "$syscall" \
	|| fail "Linux execution sidecar offsets were not shifted"
limit_get="$(awk '/^meh_tls_stack_limit_get:/,/^\.size meh_tls_stack_limit_get/' "$assembly")"
limit_set="$(awk '/^meh_tls_stack_limit_set:/,/^\.size meh_tls_stack_limit_set/' "$assembly")"
# Initial-exec TLS resolves the block through the GOT for shared libraries.
# Check the base and the dedicated slot in each accessor, not an old local-exec
# relocation spelling elsewhere in the file.
for accessor in "$limit_get" "$limit_set"; do
	printf '%s\n' "$accessor" | grep -Eq 'movq[[:space:]]+meh_tls_state@GOTTPOFF\(%rip\),[[:space:]]*%r10' \
		|| fail "Linux stack-limit accessor does not resolve its TLS block"
done
printf '%s\n' "$limit_get" | grep -Eq 'movq[[:space:]]+%fs:16\(%r10\),[[:space:]]*%rax' \
	|| fail "Linux stack-limit getter does not read the dedicated TLS slot"
printf '%s\n' "$limit_set" | grep -Eq 'movq[[:space:]]+%rdi,[[:space:]]*%fs:16\(%r10\)' \
	|| fail "Linux stack-limit setter does not write the dedicated TLS slot"
if printf '%s\n%s\n' "$limit_get" "$limit_set" | grep -q '%r15'; then
	fail "Linux stack-limit helper still uses r15"
fi

if grep -q 'meh_tls_stack_limit_set' "$bridge"; then
	fail "context bridge still changes the scheduler stack limit"
fi
grep -q 'meh_ctx_restore(rawLoadPtr(coro, CoroDescriptorReturnContextOffset))' "$bridge" \
	|| fail "completed coroutine does not restore its scheduler context"
grep -q 'meh_ctx_switch(schedulerContext, exec)' "$bridge" \
	|| fail "resumable coroutine no longer switches from scheduler context"

signal_body="$(awk '/^fn coroStackGrowthSignal\(/,/^}/' "$exec_source")"
printf '%s\n' "$signal_body" | grep -q 'meh_uc_set_stack_limit(context, rawLoadPtr(exec, CoroExecStackOffset))' \
	|| fail "arena signal growth does not update saved stack limit"
printf '%s\n' "$signal_body" | grep -q 'meh_uc_set_stack_limit(context, rawLoadPtr(exec, CoroExecCommittedOffset))' \
	|| fail "private signal growth does not update saved stack limit"

echo "coro context ABI: ok"
