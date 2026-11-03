#!/bin/sh
set -eu
root="$(cd "$(dirname "$0")/../.." && pwd)"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/meh-coro-zero.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
case "$(uname -s):$(uname -m)" in
	Darwin:arm64) target=darwin; prefix=_ ;;
	Linux:aarch64) target=linux; prefix= ;;
	FreeBSD:arm64|FreeBSD:aarch64) target=freebsd; prefix= ;;
	OpenBSD:arm64) target=openbsd; prefix= ;;
	*) echo 'coroutine zero: omitted (requires native arm64)'; exit 0 ;;
esac
# Extract the actual routine under test without linking context-switch hooks
# or replacing libc's own bzero in the test harness.
{
	printf '.text\n.globl %stest_bzero\n' "$prefix"
	awk -v label="${prefix}bzero:" '$0==label {copy=1} copy && /^\.globl/ {exit} copy {print}' \
		"$root/stdlib/runtime/asm/context_${target}_arm64.s" | sed "s/^${prefix}bzero:/${prefix}test_bzero:/"
} > "$tmp/zero.s"
cat > "$tmp/zero.c" <<'C'
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>
extern void test_bzero(void *, size_t);
int main(void) {
	size_t page = (size_t)sysconf(_SC_PAGESIZE);
	unsigned char *mapping = mmap(NULL, page * 3, PROT_NONE, MAP_PRIVATE | MAP_ANON, -1, 0);
	if (mapping == MAP_FAILED || mprotect(mapping + page, page, PROT_READ | PROT_WRITE)) { perror("mapping"); return 1; }
	unsigned char *data = mapping + page;
	for (size_t n = 0; n <= 1024; ++n) {
		for (size_t offset = 0; offset < 32; ++offset) {
			memset(data, 0xa5, page);
			test_bzero(data + offset, n);
			for (size_t i = 0; i < page; ++i) {
				unsigned char want = i >= offset && i < offset + n ? 0 : 0xa5;
				if (data[i] != want) { fprintf(stderr, "zero mismatch: length=%zu offset=%zu byte=%zu\n", n, offset, i); return 1; }
			}
		}
		memset(data, 0xa5, page);
		test_bzero(data + page - n, n);
		for (size_t i = 0; i < page; ++i) {
			if (data[i] != (i < page - n ? 0xa5 : 0)) { fprintf(stderr, "page-edge zero mismatch: %zu\n", n); return 1; }
		}
	}
	if (munmap(mapping, page * 3)) { perror("munmap"); return 1; }
	puts("coroutine zero: unaligned ranges and protected page boundaries passed");
	return 0;
}
C
"${CC:-clang}" -O2 -Wall -Wextra -Werror "$tmp/zero.c" "$tmp/zero.s" -o "$tmp/zero"
"$tmp/zero"
