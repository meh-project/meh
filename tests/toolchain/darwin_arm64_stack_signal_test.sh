#!/bin/bash
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
[[ $(uname -s) == Darwin && $(uname -m) == arm64 ]] || exit 0
source=${1:-$root/stdlib/runtime/asm/context_darwin_arm64.s}
timeout=$(command -v gtimeout || command -v timeout)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-stack-signal.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
fail() { echo "darwin_arm64_stack_signal_test: $*" >&2; exit 1; }
# Exercise the actual registration and signal trampoline with native stand-ins
# for the Meh stack policy. No compiler bootstrap or prebuilt runtime is used.
awk '
/^\.globl / { emit = ($2 == "_meh_stack_prepare" || $2 == "_meh_stack_growth_handler") }
emit { print }
' "$source" > "$tmp/signal.s"
cat > "$tmp/main.c" <<'C'
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/mman.h>
#include <sys/wait.h>
#include <unistd.h>

extern void meh_stack_prepare(void);
extern void meh_stack_growth_handler(int, siginfo_t *, void *);
static void *alt_stack, *guard;
static size_t page;
static volatile sig_atomic_t handled;
void *alt_get(void) __asm__("_meh_tls_alt_stack_get");
void alt_set(void *p) __asm__("_meh_tls_alt_stack_set");
void *reserve(size_t size) __asm__("_mehfn.coroMemReserve");
int commit(void *p, size_t size, int protection) __asm__("_mehfn.coroMemCommit");
void oom(void) __asm__("_mehfn.meh_oom");
int growth(uintptr_t fault, void *context) __asm__("_mehfn.coroStackGrowthSignal");
void *alt_get(void) { return alt_stack; }
void alt_set(void *p) { alt_stack = p; }
void *reserve(size_t size)
{
	void *p = mmap(NULL, size, PROT_NONE, MAP_PRIVATE | MAP_ANON, -1, 0);
	return p == MAP_FAILED ? NULL : p;
}
int commit(void *p, size_t size, int protection) { return mprotect(p, size, protection); }
void oom(void) { _exit(90); }
int growth(uintptr_t fault, void *context)
{
	char local;
	if (fault != (uintptr_t)guard) return 0;
	if (!context || (uintptr_t)&local < (uintptr_t)alt_stack ||
		(uintptr_t)&local >= (uintptr_t)alt_stack + 262144) _exit(91);
	if (mprotect(guard, page, PROT_READ | PROT_WRITE)) _exit(92);
	handled++;
	return 1;
}
int main(void)
{
	struct sigaction action;
	stack_t stack;
	alarm(3);
	meh_stack_prepare();
	if (sigaction(SIGSEGV, NULL, &action) ||
		action.sa_sigaction != meh_stack_growth_handler ||
		(action.sa_flags & (SA_SIGINFO | SA_ONSTACK)) != (SA_SIGINFO | SA_ONSTACK) ||
		action.sa_mask != 0 || sigaltstack(NULL, &stack) ||
		stack.ss_sp != alt_stack || stack.ss_size != 262144) {
		fputs("incorrect stack signal registration\n", stderr); return 1;
	}
	page = (size_t)getpagesize();
	guard = reserve(page);
	if (!guard) return 2;
	*(volatile char *)guard = 42;
	if (handled != 1 || *(volatile char *)guard != 42) return 3;
	// A declined fault must restore the default disposition and retain its
	// original signal, rather than returning through a damaged saved frame.
	pid_t child = fork();
	if (child == -1) return 4;
	if (child == 0) { alarm(2); raise(SIGBUS); _exit(93); }
	int status;
	if (waitpid(child, &status, 0) != child || !WIFSIGNALED(status) ||
		WTERMSIG(status) != SIGBUS) {
		fputs("declined fault did not terminate with SIGBUS\n", stderr); return 5;
	}
	return 0;
}
C
if ! "$timeout" -k 2 30 clang "$tmp/main.c" "$tmp/signal.s" -o "$tmp/probe" > "$tmp/build.log" 2>&1; then
	cat "$tmp/build.log" >&2; fail 'could not build stack signal probe'
fi
if ! "$timeout" -k 2 10 "$tmp/probe" > "$tmp/stdout" 2> "$tmp/stderr"; then
	cat "$tmp/stdout" "$tmp/stderr" >&2; fail 'stack signal probe failed'
fi
[[ ! -s "$tmp/stdout" && ! -s "$tmp/stderr" ]] || fail 'unexpected probe output'
echo 'Darwin arm64 stack signals use the alternate stack and preserve declined signals'
