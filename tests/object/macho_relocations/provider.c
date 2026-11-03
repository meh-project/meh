long values[3] __attribute__((aligned(4096))) = {17, 25, 33};
_Thread_local long tls = 91;
int callee(void) { return 25; }
