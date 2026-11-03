#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <stdlib.h>

typedef void *(*copier)(const void *, uintptr_t);
#define COPY(n) extern void *copy_probe_##n##_normal(const void *, uintptr_t); extern void *copy_probe_##n##_tsan(const void *, uintptr_t)
COPY(0); COPY(1); COPY(2); COPY(3); COPY(4); COPY(5); COPY(6); COPY(7); COPY(8);
extern void *copy_probe_9_normal(const void *, uintptr_t);
#define ZERO(n) extern void *zero_probe_##n(void)
ZERO(0); ZERO(1); ZERO(2); ZERO(3); ZERO(4); ZERO(5); ZERO(6);
static unsigned char source[32768], allocation[32800];
static size_t size, reads, writes;
static unsigned current, allocated, hooks[16], strings, records, sets;
static int instrumented;
static uintptr_t supplied_pc, observed_pc;
static void fail(const char *message) { fprintf(stderr, "record helper %u: %s\n", current, message); exit(1); }
static void clobber(void)
{
	__asm__ volatile("mov x9, #9\nmov x10, #10\nmov x11, #11\nmov x12, #12\nmov x13, #13\nmov x14, #14\nmov x15, #15\nmov x16, #16\nmov x17, #17"
		: : : "x9", "x10", "x11", "x12", "x13", "x14", "x15", "x16", "x17", "memory");
}
static void word(unsigned char *data, size_t offset, uintptr_t value) { memcpy(data + offset, &value, 8); }
void *copy_alloc(uint64_t amount)
{
	if (amount != size || allocated++) fail("allocation size/count");
	memset(allocation, 0xa5, sizeof allocation); memset(allocation + 16, 0xcc, size); clobber(); return allocation + 16;
}
uintptr_t copy_zero_string(void) { strings++; clobber(); return 101; }
uintptr_t copy_zero_record(void) { records++; clobber(); return 202; }
uintptr_t copy_zero_set(void) { sets++; clobber(); return 303; }
static void retain(unsigned kind, uintptr_t actual, uintptr_t expected) { if (actual != expected) fail("retained wrong payload"); hooks[kind]++; clobber(); }
void copy_retain_string(uintptr_t p) { retain(0, p, 101); }
void copy_retain_map(uintptr_t p) { retain(1, p, 102); }
void copy_retain_set(uintptr_t p) { retain(2, p, 103); }
void copy_retain_list(uintptr_t p) { retain(3, p, 104); }
void copy_retain_reference(uintptr_t p) { if (p != 105 && p != 106) fail("retained wrong reference"); hooks[4]++; clobber(); }
uintptr_t copy_record(uintptr_t p, uintptr_t pc)
{
	if (p != 107 || (instrumented && pc != observed_pc)) fail("nested copy operand/PC"); hooks[5]++; clobber(); return 202;
}
void copy_weak_store(void *slot, uintptr_t p)
{
	if (slot != allocation + 16 || p != 105) fail("weak slot registration"); hooks[6]++; clobber();
}
static void access(const void *address, uintptr_t pc, size_t width, int writing)
{
	size_t index = writing ? writes : reads;
	if (!instrumented || !pc || (supplied_pc && pc != supplied_pc) || (observed_pc && pc != observed_pc)) fail("instrumentation PC");
	observed_pc = pc;
	size_t offset = index * 8, expected_width = size - offset < 8 ? 4 : 8;
	if (offset >= size || expected_width != width || address != (writing ? allocation + 16 : source) + offset) fail("instrumentation address/width");
	if (writing) {
		if (reads != writes + 1) fail("write before read");
		for (size_t i = 0; i < width; i++) if (allocation[16 + offset + i] != 0xcc) fail("word copied before write hook");
		memset(allocation + 16 + offset, 0x55, width); writes++;
	} else { if (reads != writes) fail("next read before current write"); reads++; }
	clobber();
}
void copy_read4_pc(const void *p, uintptr_t pc) { access(p, pc, 4, 0); }
void copy_read8_pc(const void *p, uintptr_t pc) { access(p, pc, 8, 0); }
void copy_write4_pc(const void *p, uintptr_t pc) { access(p, pc, 4, 1); }
void copy_write8_pc(const void *p, uintptr_t pc) { access(p, pc, 8, 1); }
static void reset(void)
{
	allocated = 0; reads = writes = 0; observed_pc = 0; strings = records = sets = 0; memset(hooks, 0, sizeof hooks);
}
static void guards(void)
{
	for (size_t i = 0; i < 16; i++) if (allocation[i] != 0xa5 || allocation[size + 16 + i] != 0xa5) fail("storage bounds");
}
int check_record_helpers(void)
{
	static copier normal[] = {copy_probe_0_normal,copy_probe_1_normal,copy_probe_2_normal,copy_probe_3_normal,copy_probe_4_normal,copy_probe_5_normal,copy_probe_6_normal,copy_probe_7_normal,copy_probe_8_normal,copy_probe_9_normal};
	static copier tsan[] = {copy_probe_0_tsan,copy_probe_1_tsan,copy_probe_2_tsan,copy_probe_3_tsan,copy_probe_4_tsan,copy_probe_5_tsan,copy_probe_6_tsan,copy_probe_7_tsan,copy_probe_8_tsan};
	static const size_t sizes[] = {4,8,12,80,24,28,12,4104,16380,32768};
	unsigned char expected[32768], original[32768];
	for (current = 0; current < 10; current++) for (instrumented = 0; instrumented <= 1; instrumented++) {
		if (current == 9 && instrumented) continue;
		size = sizes[current]; copier copy = instrumented ? tsan[current] : normal[current];
		for (unsigned pc_mode = 0; pc_mode < 2; pc_mode++) {
			supplied_pc = pc_mode ? UINT64_C(0x123456789abcdef0) : 0;
			reset(); if (copy(NULL, supplied_pc) || allocated || reads || writes) fail("nil copy did work");
			unsigned tags = current == 5 ? 5 : 1;
			for (unsigned tag = 0; tag < tags; tag++) {
				reset(); for (size_t i = 0; i < size; i++) source[i] = (unsigned char)(i * 13 + 7);
				unsigned expected_hooks[16] = {0};
				if (current == 3) {
					word(source,0,105); word(source,8,101); word(source,16,102); word(source,24,103); word(source,32,104);
					word(source,40,105); word(source,48,106); word(source,56,999); word(source,64,107); word(source,72,101);
					expected_hooks[0]=2; expected_hooks[1]=expected_hooks[2]=expected_hooks[3]=expected_hooks[5]=expected_hooks[6]=1; expected_hooks[4]=2;
				}
				if (current == 5) {
					uint32_t value = tag; memcpy(source,&value,4);
					if (tag == 0) { word(source,4,101); expected_hooks[0]=1; }
					if (tag == 1) { source[4]=1; word(source,5,101); word(source,13,105); expected_hooks[0]=expected_hooks[4]=1; }
					if (tag == 2) { word(source,4,102); word(source,12,106); word(source,20,999); expected_hooks[1]=expected_hooks[4]=1; }
				}
				memcpy(original,source,size); memcpy(expected,source,size); if (current == 3) word(expected,64,202);
				if (copy(source,supplied_pc) != allocation + 16 || allocated != 1 || memcmp(allocation + 16,expected,size) || memcmp(source,original,size)) fail("copy contents/return value");
				if (memcmp(hooks,expected_hooks,sizeof hooks)) fail("copy ownership operations");
				size_t chunks=(size+7)/8;
				if (reads != (instrumented ? chunks : 0) || writes != reads) fail("copy instrumentation count");
				guards();
			}
		}
	}
	static void *(*zeros[])(void) = {zero_probe_0,zero_probe_1,zero_probe_2,zero_probe_3,zero_probe_4,zero_probe_5,zero_probe_6};
	static const size_t zero_sizes[] = {8,56,8,40,12,4,32768};
	for (current = 0; current < 7; current++) {
		size = zero_sizes[current]; instrumented=0; reset(); memset(expected,0,size);
		if (current == 1) { word(expected,0,101); word(expected,8,303); word(expected,16,202); }
		if (current == 3) word(expected,5,101);
		if (zeros[current]() != allocation + 16 || allocated != 1 || memcmp(allocation + 16,expected,size)) fail("zero contents/return value");
		if (strings != (current == 1 || current == 3) || records != (current == 1)) fail("zero managed fields/first variant case");
		if (sets != (current == 1)) fail("zero set fields");
		guards();
	}
	return 0;
}
