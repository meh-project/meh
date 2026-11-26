#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: macho_amd64_unwind_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
[ "$(uname -s)" = Darwin ] || exit 0
if ! /usr/bin/arch -x86_64 /usr/bin/true 2>/dev/null; then
	printf 'Skipping Intel unwind test because Rosetta is unavailable\n'
	exit 0
fi
export TMPDIR=${TMPDIR:-/tmp/meh-build}
mkdir -p "$TMPDIR"
tmp=$(mktemp -d "$TMPDIR/meh-macho-amd64-unwind.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Intel unwind artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
cat > "$tmp/frames.S" <<'ASM'
.text
.globl _outer, _inner, _discarded
.private_extern _discarded
_outer:
.cfi_startproc
 pushq %rbp
 .cfi_def_cfa_offset 16
 .cfi_offset %rbp, -16
 movq %rsp, %rbp
 .cfi_def_cfa_register %rbp
 callq _inner
 popq %rbp
 retq
.cfi_endproc
_inner:
.cfi_startproc
 pushq %r12
 .cfi_def_cfa_offset 16
 .cfi_offset %r12, -16
 movq %rsp, %r12
 .cfi_def_cfa_register %r12
 callq *%rdi
 movl $42, %eax
 popq %r12
 retq
.cfi_endproc
_discarded:
.cfi_startproc
 pushq %rbp
 .cfi_def_cfa_offset 16
 .cfi_offset %rbp, -16
 movq %rsp, %rbp
 .cfi_def_cfa_register %rbp
#ifdef CHECK_DEAD
 callq _undefined_if_retained
#endif
 popq %rbp
 retq
.cfi_endproc
.subsections_via_symbols
ASM
cat > "$tmp/probe.c" <<'C'
#include <assert.h>
#include <dlfcn.h>
#include <stdint.h>
#include <unwind.h>

static uintptr_t outer_pc, inner_pc;
static unsigned visited;

static _Unwind_Reason_Code visit(struct _Unwind_Context *context, void *unused) {
	(void)unused;
	uintptr_t pc = _Unwind_GetIP(context);
	if (pc == outer_pc + 9) visited |= 1;
	if (pc == inner_pc + 7) visited |= 2;
	return _URC_NO_REASON;
}

static void capture(void) { _Unwind_Backtrace(visit, 0); }

#ifdef LINKED
extern int outer(void (*capture)(void));
extern void inner(void);
#endif

int main(int argc, char **argv) {
	int (*call)(void (*)(void));
#ifdef LINKED
	(void)argc;
	(void)argv;
	call = outer;
	inner_pc = (uintptr_t)inner;
#else
	assert(argc == 2);
	void *handle = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
	assert(handle);
	call = dlsym(handle, "outer");
	inner_pc = (uintptr_t)dlsym(handle, "inner");
#endif
	outer_pc = (uintptr_t)call;
	assert(call && inner_pc);
	assert(call(capture) == 42 && visited == 3);
	return 0;
}
C
sdk=$(/usr/bin/xcrun --sdk macosx --show-sdk-path)
/usr/bin/clang -target x86_64-apple-macos15 -c "$tmp/frames.S" -o "$tmp/frames.o"
/usr/bin/clang -target x86_64-apple-macos15 -DCHECK_DEAD -c "$tmp/frames.S" -o "$tmp/dead.o"
/usr/bin/clang -target x86_64-apple-macos15 -O2 -DLINKED -c "$tmp/probe.c" -o "$tmp/main.o"
/usr/bin/clang -target x86_64-apple-macos15 -O2 "$tmp/probe.c" -o "$tmp/probe"
if [ -n "${MEH_TEST_MLD:-}" ]; then
	mld=$MEH_TEST_MLD
else
	mld=$tmp/mld
	MEH_BACKEND= MEH_CACHE_DIR="${MEH_CACHE_DIR:-$tmp/cache}" "$compiler" build "$root/tools/mld/main.meh" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib --strip always -o "$mld"
fi
for linker in /usr/bin/ld "$mld"; do
	"$linker" -arch x86_64 -platform_version macos 15.0 15.0 -syslibroot "$sdk" -lSystem -dead_strip -dylib "$tmp/dead.o" -o "$tmp/frames.dylib"
	"$linker" -arch x86_64 -platform_version macos 15.0 15.0 -syslibroot "$sdk" -lSystem -dead_strip "$tmp/main.o" "$tmp/frames.o" -o "$tmp/program"
	for image in "$tmp/frames.dylib" "$tmp/program"; do
		if [ "$linker" = /usr/bin/ld ]; then /usr/bin/codesign -s - -f "$image"; fi
		/usr/bin/codesign --verify "$image"
		/usr/bin/dyld_info -validate_only "$image"
	done
	/usr/bin/arch -x86_64 "$tmp/probe" "$tmp/frames.dylib"
	/usr/bin/arch -x86_64 "$tmp/program"
done

for field in personality lsda; do
	personality=0; lsda=0
	if [ "$field" = personality ]; then personality=_unsupported_personality; else lsda=_unsupported_lsda; fi
	cat > "$tmp/unsupported.s" <<ASM
.section __LD,__compact_unwind,regular,debug
.p2align 3
.quad _outer
.long 11, 0x01000000
.quad $personality, $lsda
ASM
	/usr/bin/clang -target x86_64-apple-macos15 -c "$tmp/unsupported.s" -o "$tmp/unsupported.o"
	cp "$tmp/frames.dylib" "$tmp/expected.dylib"
	if "$mld" -arch x86_64 -platform_version macos 15.0 15.0 -syslibroot "$sdk" -lSystem -dead_strip -dylib "$tmp/dead.o" "$tmp/unsupported.o" -o "$tmp/frames.dylib" 2>"$tmp/error"; then
		printf 'Accepted unsupported compact unwind %s\n' "$field" >&2
		exit 1
	fi
	grep -q 'missing DWARF exception metadata for compact unwind range' "$tmp/error"
	cmp "$tmp/expected.dylib" "$tmp/frames.dylib"
done
