#define _POSIX_C_SOURCE 200809L
#include <errno.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <sys/resource.h>
#include <sys/wait.h>
#include <unistd.h>

uint32_t handler_result;
extern void meh_stack_growth_handler(int, siginfo_t *, void *);
extern int check_signal_context(void);
extern int check_frame_chain(void);
extern int check_native_mutex(void);
extern int check_native_condition(void);

// The rest of the context object is linked unchanged, but never entered here.
// Trap accidental calls to these unrelated runtime entries.
#define UNUSED_ENTRY(name) \
	void name(void) __asm__("mehfn." #name); \
	void name(void) { _exit(98); }
UNUSED_ENTRY(coroMemCommit)
UNUSED_ENTRY(coroMemReserve)
UNUSED_ENTRY(coroMorestack)
UNUSED_ENTRY(coroNativeWorkerThread)
UNUSED_ENTRY(coroRuntimeMain)
UNUSED_ENTRY(coroStart)
UNUSED_ENTRY(meh_oom)
UNUSED_ENTRY(runtimeStartup)

static int probe(int signal_number, uint32_t result)
{
	pid_t child = fork();
	if (child < 0) { perror("fork"); return 1; }
	if (child == 0) {
		handler_result = result;
		struct sigaction action = {0};
		action.sa_sigaction = meh_stack_growth_handler;
		action.sa_flags = SA_SIGINFO;
		if (sigemptyset(&action.sa_mask) || sigaction(signal_number, &action, NULL)) _exit(97);
		if (raise(signal_number)) _exit(96);
		if (!(result & 1)) _exit(99);
		if (raise(signal_number)) _exit(95);
		_exit(0);
	}
	int status;
	while (waitpid(child, &status, 0) < 0) {
		if (errno == EINTR) continue;
		perror("waitpid"); return 1;
	}
	if (result & 1) {
		if (WIFEXITED(status) && WEXITSTATUS(status) == 0) return 0;
	} else if (WIFSIGNALED(status) && WTERMSIG(status) == signal_number) return 0;
	fprintf(stderr, "signal %d, callback %#x: unexpected child status %#x\n", signal_number, result, status);
	return 1;
}

int main(void)
{
	struct rlimit limit = {0, 0};
	if (setrlimit(RLIMIT_CORE, &limit)) { perror("setrlimit"); return 1; }
	if (check_signal_context()) return 1;
	if (check_frame_chain()) return 1;
	if (check_native_mutex()) return 1;
	if (check_native_condition()) return 1;
	if (probe(SIGUSR1, 0) || probe(SIGUSR2, 0) || probe(SIGUSR1, 0x100) || probe(SIGUSR2, 0x101)) return 1;
	puts("Linux amd64 context, frame chains, mutex/condition and signals passed");
	return 0;
}
