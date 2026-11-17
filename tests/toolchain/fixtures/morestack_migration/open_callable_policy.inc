#include <signal.h>
#include <sys/wait.h>
#include <unistd.h>

static uint64_t open_case(uint64_t n,uintptr_t text) {
	struct open_callable callback=OpenMakeReader(text);
#ifndef LLVM_CONTROL
	static const unsigned char tag[]={15,31,132,0,77,69,72,49};
	const uintptr_t *table=(const uintptr_t *)callback.table;
	if(memcmp((void *)table[0],tag,8) || memcmp((void *)table[1],tag,8))
		fail("native callable entry marker");
#endif
	return OpenReadFn(callback,(int64_t)n);
}

#ifndef LLVM_CONTROL
static struct owned_string open_immortal={INT32_MAX,(uintptr_t)"external",0,8};
static uintptr_t open_foreign_read(uintptr_t data) { (void)data; return (uintptr_t)&open_immortal; }
static void open_foreign_drop(uintptr_t data) { (void)data; }
static void open_contract_controls(void) {
	int32_t immortal=INT32_MAX;
	uintptr_t table[]={(uintptr_t)open_foreign_drop,(uintptr_t)open_foreign_read,0};
	struct open_callable callback={(uintptr_t)&immortal,(uintptr_t)table};
	if(OpenReadFn(callback,0)!=8) fail("ordinary C callback on host stack");
	for(int drop=0;drop<2;++drop) {
		pid_t child=fork(); if(child<0) fail("callable contract fork");
		if(!child) {
			limit=1; owned_current=NULL; owned_callable_mode=1;
			uintptr_t copied[3];
			if(drop) {
				callback=OpenMakeReader((uintptr_t)&open_immortal);
				memcpy(copied,(void *)callback.table,sizeof copied);
				copied[0]=(uintptr_t)open_foreign_drop; callback.table=(uintptr_t)copied;
			}
			(void)OpenReadFn(callback,0); _exit(99);
		}
		int status=0;
		if(waitpid(child,&status,0)!=child || !WIFSIGNALED(status) || WTERMSIG(status)!=SIGILL)
			fail("untagged movable-stack callable was not rejected");
	}
}
#endif
