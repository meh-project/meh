#include <assert.h>
#include <inttypes.h>
#include <mach-o/loader.h>
#include <mach-o/nlist.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static unsigned char *data;
static size_t length;
static void *at(size_t offset, size_t size) {
	assert(offset <= length && size <= length - offset);
	return data + offset;
}
static void save(const char *directory, const char *name) {
	char path[4096]; assert(snprintf(path, sizeof(path), "%s/%s", directory, name) < (int)sizeof(path));
	FILE *file = fopen(path, "wb"); assert(file && fwrite(data, 1, length, file) == length && !fclose(file));
}
static void bad32(const char *directory, const char *name, size_t offset, uint32_t value) {
	uint32_t old; memcpy(&old, at(offset, 4), 4); memcpy(at(offset, 4), &value, 4);
	save(directory, name); memcpy(at(offset, 4), &old, 4);
}
static void fixture(const char *directory) {
	length = 616; data = calloc(length, 1); assert(data);
	struct mach_header_64 *header = at(0, sizeof(*header));
	header->magic = MH_MAGIC_64; header->cputype = CPU_TYPE_ARM64; header->filetype = MH_DYLIB;
	header->ncmds = 5; header->sizeofcmds = 296;
	struct segment_command_64 *segment = at(32, sizeof(*segment));
	segment->cmd = LC_SEGMENT_64; segment->cmdsize = 152; strcpy(segment->segname, "__TEXT");
	segment->vmaddr = 0x1000; segment->vmsize = 0x1000; segment->filesize = length;
	segment->maxprot = segment->initprot = 5; segment->nsects = 1;
	struct section_64 *section = at(104, sizeof(*section));
	strcpy(section->sectname, "__text"); strcpy(section->segname, "__TEXT");
	section->addr = 0x1200; section->size = 4; section->offset = 512; section->align = 2;
	section->flags = S_REGULAR | S_ATTR_PURE_INSTRUCTIONS | S_ATTR_SOME_INSTRUCTIONS;
	struct symtab_command *symbols = at(184, sizeof(*symbols));
	symbols->cmd = LC_SYMTAB; symbols->cmdsize = 24; symbols->symoff = 520; symbols->nsyms = 4;
	symbols->stroff = 584; symbols->strsize = 32;
	struct dysymtab_command *dynamic = at(208, sizeof(*dynamic));
	dynamic->cmd = LC_DYSYMTAB; dynamic->cmdsize = 80; dynamic->nlocalsym = 2;
	dynamic->iextdefsym = 2; dynamic->nextdefsym = 2; dynamic->iundefsym = 4;
	struct load_command *unknown = at(288, sizeof(*unknown)); unknown->cmd = 0x7fff; unknown->cmdsize = 16;
	uint64_t payload = UINT64_C(0x123456789abcdef0); memcpy(at(296, 8), &payload, 8);
	struct uuid_command *uuid = at(304, sizeof(*uuid)); uuid->cmd = LC_UUID; uuid->cmdsize = 24;
	for (unsigned i = 0; i < 16; ++i) uuid->uuid[i] = (unsigned char)i;
	uint32_t instruction = 0xd65f03c0; memcpy(at(512, 4), &instruction, 4);
	const char strings[] = "\0file.meh\0_private\0_max\0_alias\0";
	assert(sizeof(strings) <= symbols->strsize); memcpy(at(584, sizeof(strings)), strings, sizeof(strings));
	struct nlist_64 *n = at(520, 4 * sizeof(*n));
	n[0].n_un.n_strx = 1; n[0].n_type = 100; /* N_SO STABS */
	n[1].n_un.n_strx = 10; n[1].n_type = N_SECT | N_PEXT; n[1].n_sect = 1; n[1].n_value = section->addr;
	n[2].n_un.n_strx = 19; n[2].n_type = N_ABS | N_EXT; n[2].n_value = UINT64_MAX;
	n[3].n_un.n_strx = 24; n[3].n_type = N_INDR | N_EXT; n[3].n_value = 10;
	save(directory, "fixture.dylib");
	bad32(directory, "bad-magic", 0, 0);
	bad32(directory, "bad-machine", 4, CPU_TYPE_X86_64);
	bad32(directory, "bad-filetype", 12, MH_OBJECT);
	bad32(directory, "bad-reserved", 28, 1);
	bad32(directory, "bad-command-count", 16, 6);
	bad32(directory, "bad-command-extent", 20, 288);
	bad32(directory, "bad-command-alignment", 36, 148);
	bad32(directory, "bad-command-zero", 36, 0);
	bad32(directory, "bad-sections", 96, 2);
	bad32(directory, "bad-segment-file", 80, (uint32_t)length + 1);
	bad32(directory, "bad-segment-protection", 92, 7);
	bad32(directory, "bad-section-segment", 120, 0);
	bad32(directory, "bad-section-address", 136, 0x2000);
	bad32(directory, "bad-section-size", 144, 0x1000);
	bad32(directory, "bad-section-file", 152, (uint32_t)length);
	bad32(directory, "bad-section-alignment", 156, 64);
	bad32(directory, "bad-section-relocations", 164, 1000);
	bad32(directory, "bad-symbol-offset", 192, (uint32_t)length);
	bad32(directory, "bad-symbol-count", 196, UINT32_MAX);
	bad32(directory, "bad-string-size", 204, UINT32_MAX);
	bad32(directory, "bad-group-start", 224, 5);
	bad32(directory, "bad-indirect-table", 268, 1000);
	bad32(directory, "bad-duplicate-symbol-command", 304, LC_SYMTAB);
	bad32(directory, "bad-symbol-type", 520 + 16 + 4, 4);
	bad32(directory, "bad-symbol-section", 520 + 16 + 4, 0x021e);
	bad32(directory, "bad-symbol-string", 520, 32);
	bad32(directory, "bad-indirect-string", 520 + 48 + 8, UINT32_MAX);
	free(data);
}
static void inspect(const char *path) {
	FILE *file = fopen(path, "rb"); assert(file && !fseek(file, 0, SEEK_END));
	length = (size_t)ftell(file); rewind(file); data = malloc(length); assert(data && fread(data, 1, length, file) == length && !fclose(file));
	struct mach_header_64 *h = at(0, sizeof(*h)); assert(h->magic == MH_MAGIC_64);
	printf("H %u %u %u %u\n", (unsigned)h->cputype, (unsigned)h->cpusubtype, h->filetype, h->flags);
	struct symtab_command *st = NULL;
	size_t offset = sizeof(*h);
	for (unsigned i = 0; i < h->ncmds; ++i) {
		struct load_command *lc = at(offset, sizeof(*lc)); at(offset, lc->cmdsize);
		printf("C %u %zu %u\n", lc->cmd, offset, lc->cmdsize); if (lc->cmd == LC_SYMTAB) st = at(offset, sizeof(*st));
		offset += lc->cmdsize;
	}
	for (unsigned pass = 0; pass < 2; ++pass) {
		offset = sizeof(*h);
		for (unsigned i = 0; i < h->ncmds; ++i) {
			struct load_command *lc = at(offset, sizeof(*lc));
			if (lc->cmd == LC_SEGMENT_64) {
				struct segment_command_64 *s = at(offset, sizeof(*s));
				if (!pass) printf("G %.16s %" PRIu64 " %" PRIu64 " %" PRIu64 " %" PRIu64 " %u %u %u\n", s->segname, s->vmaddr, s->vmsize, s->fileoff, s->filesize, (unsigned)s->maxprot, (unsigned)s->initprot, s->flags);
				else {
					struct section_64 *section = at(offset + sizeof(*s), s->nsects * sizeof(*section));
					for (unsigned j = 0; j < s->nsects; ++j) {
						struct section_64 *v = section + j;
						printf("S %.16s %.16s %" PRIu64 " %" PRIu64 " %u %u %u %u %u %u %u %u\n", v->segname, v->sectname, v->addr, v->size, v->offset, v->align, v->reloff, v->nreloc, v->flags, v->reserved1, v->reserved2, v->reserved3);
					}
				}
			}
			offset += lc->cmdsize;
		}
	}
	if (st) {
		struct nlist_64 *symbols = at(st->symoff, st->nsyms * sizeof(*symbols)); char *strings = at(st->stroff, st->strsize);
		for (unsigned i = 0; i < st->nsyms; ++i) {
			struct nlist_64 *n = symbols + i; assert(n->n_un.n_strx < st->strsize);
			const char *target = ""; if (!(n->n_type & N_STAB) && (n->n_type & N_TYPE) == N_INDR) { assert(n->n_value < st->strsize); target = strings + n->n_value; }
			printf("N %s %u %u %u %" PRIu64 " %s\n", strings + n->n_un.n_strx, n->n_type, n->n_sect, (unsigned short)n->n_desc, n->n_value, target);
		}
	}
	free(data);
}
int main(int argc, char **argv) {
	assert(argc == 3); if (!strcmp(argv[1], "fixtures")) fixture(argv[2]); else { assert(!strcmp(argv[1], "inspect")); inspect(argv[2]); } return 0;
}
