#!/bin/sh
set -eu
linker=${1:?usage: mld_weak_exports_test.sh MLD}
case "$linker" in /*) ;; *) linker="$PWD/$linker" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
tmp=$(mktemp -d /tmp/meh-mld-weak.XXXXXX)
trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/weak.s" <<'ASM'
.text
.globl _answer
.weak_definition _answer
_answer: mov w0, #42
 ret
.subsections_via_symbols
ASM
cat > "$tmp/call.s" <<'ASM'
.text
.globl _call
_call: b _answer
ASM
cat > "$tmp/pointer.s" <<'ASM'
.data
.globl _pointer
_pointer: .quad _answer
ASM
cat > "$tmp/got.s" <<'ASM'
.text
.globl _get
_get:
 adrp x0, _answer@GOTPAGE
 ldr x0, [x0, _answer@GOTPAGEOFF]
 ret
ASM
cat > "$tmp/branch-addend.s" <<'ASM'
.text
.globl _call_offset
_call_offset: b _answer+4
ASM
cat > "$tmp/local.s" <<'ASM'
.section __TEXT,__text,regular,pure_instructions
Lprior: ret
.globl _answer
.weak_definition _answer
_answer: mov w0, #42
 ret
.section __TEXT,__other,regular,pure_instructions
.globl _use_prior
_use_prior:
	b Lprior
.subsections_via_symbols
ASM
cat > "$tmp/local-alias.s" <<'ASM'
.section __TEXT,__text,regular,pure_instructions
.globl _answer
.weak_definition _answer
_answer:
local_alias:
 mov w0, #42
 ret
.section __TEXT,__other,regular,pure_instructions
.globl _use_alias
_use_alias:
	b local_alias
.subsections_via_symbols
ASM
# Temporary labels are canonicalised into a relocation to the weak symbol;
# a persistent local alias remains distinguishable and binds locally.
sed 's/local_alias/Lalias/g' "$tmp/local-alias.s" > "$tmp/canonical-alias.s"
cat > "$tmp/absolute.s" <<'ASM'
.globl _answer
.weak_definition _answer
_answer = 42
ASM
cat > "$tmp/alias.s" <<'ASM'
.text
.globl _answer, _alias
.weak_definition _answer
_answer:
_alias: mov w0, #42
	ret
.subsections_via_symbols
ASM
cat > "$tmp/dead-pointer.s" <<'ASM'
.data
.globl _dead_pointer
.private_extern _dead_pointer
_dead_pointer: .quad _answer
.subsections_via_symbols
ASM
for name in weak call pointer got branch-addend local local-alias canonical-alias absolute alias dead-pointer; do
	clang -target arm64-apple-macos11 -c "$tmp/$name.s" -o "$tmp/$name.o"
done
cat > "$tmp/probe.c" <<'C'
#include <dlfcn.h>
#include <string.h>
int main(int argc, char **argv) {
 if (argc != 2 && argc != 3) return 1;
 void *h = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
 if (!h) return 2;
 int (*answer)(void) = (int (*)(void))dlsym(h, "answer");
 if (!answer || answer() != 42) return 3;
 if (argc == 3 && strcmp(argv[2], "call") == 0) {
  int (*call)(void) = (int (*)(void))dlsym(h, "call");
  if (!call || call() != 42) return 4;
 }
 if (argc == 3 && strcmp(argv[2], "pointer") == 0) {
  void **pointer = dlsym(h, "pointer");
  if (!pointer || *pointer != (void *)answer) return 5;
 }
 if (argc == 3 && strcmp(argv[2], "got") == 0) {
  void *(*get)(void) = (void *(*)(void))dlsym(h, "get");
  if (!get || get() != (void *)answer) return 6;
 }
 if (argc == 3 && strcmp(argv[2], "canonical-alias") == 0) {
  int (*use_alias)(void) = (int (*)(void))dlsym(h, "use_alias");
  if (!use_alias || use_alias() != 42) return 7;
 }
 if (argc == 3 && strcmp(argv[2], "alias") == 0) {
  int (*alias)(void) = (int (*)(void))dlsym(h, "alias");
  if (!alias || alias() != 42 || alias != answer) return 8;
 }
 if (argc == 3 && strcmp(argv[2], "local-alias") == 0) {
  int (*use_alias)(void) = (int (*)(void))dlsym(h, "use_alias");
  if (!use_alias || use_alias() != 42) return 9;
 }
 return dlclose(h) != 0;
}
C
clang "$tmp/probe.c" -o "$tmp/probe"
"$linker" -arch arm64 -dylib -platform_version macos 11 11 -dead_strip -o "$tmp/discarded.dylib" "$tmp/weak.o" "$tmp/dead-pointer.o"
codesign -s - -f "$tmp/discarded.dylib"
"$tmp/probe" "$tmp/discarded.dylib"
for policy in whole dead; do
	set --
	if [ "$policy" = dead ]; then set -- -dead_strip; fi
	"$linker" -arch arm64 -dylib -platform_version macos 11 11 "$@" -o "$tmp/$policy.dylib" "$tmp/weak.o"
	otool -hv "$tmp/$policy.dylib" > "$tmp/header"
	grep -q 'WEAK_DEFINES BINDS_TO_WEAK' "$tmp/header"
	xcrun dyld_info -exports "$tmp/$policy.dylib" > "$tmp/exports"
	grep -q '_answer.*\[weak-def\]' "$tmp/exports"
	codesign -s - -f "$tmp/$policy.dylib"
	"$tmp/probe" "$tmp/$policy.dylib"
	for fixture in call pointer got; do
		"$linker" -arch arm64 -dylib -platform_version macos 11 11 "$@" -o "$tmp/$fixture-$policy.dylib" "$tmp/weak.o" "$tmp/$fixture.o"
		codesign -s - -f "$tmp/$fixture-$policy.dylib"
		"$tmp/probe" "$tmp/$fixture-$policy.dylib" "$fixture"
	done
	if "$linker" -arch arm64 -dylib -platform_version macos 11 11 "$@" -o "$tmp/rejected" "$tmp/weak.o" "$tmp/branch-addend.o" > "$tmp/error" 2>&1; then
		echo 'accepted an addend into a coalescing branch stub' >&2; exit 1
	fi
	grep -q 'dynamic branch addends are unsupported' "$tmp/error"
	"$linker" -arch arm64 -dylib -platform_version macos 11 11 "$@" -o "$tmp/canonical-$policy.dylib" "$tmp/canonical-alias.o"
	codesign -s - -f "$tmp/canonical-$policy.dylib"
	"$tmp/probe" "$tmp/canonical-$policy.dylib" canonical-alias
	for fixture in alias local-alias; do
		"$linker" -arch arm64 -dylib -platform_version macos 11 11 "$@" -o "$tmp/$fixture-$policy.dylib" "$tmp/$fixture.o"
		codesign -s - -f "$tmp/$fixture-$policy.dylib"
		"$tmp/probe" "$tmp/$fixture-$policy.dylib" "$fixture"
	done
	"$linker" -arch arm64 -dylib -platform_version macos 15 15 "$@" -o "$tmp/absolute-$policy.dylib" "$tmp/absolute.o"
	xcrun dyld_info -exports "$tmp/absolute-$policy.dylib" > "$tmp/exports"
	grep -q '0x0000002A.*_answer.*\[absolute\]' "$tmp/exports"
	if grep -q '\[weak-def\]' "$tmp/exports"; then echo 'absolute export kept weak flag' >&2; exit 1; fi
	if ! "$linker" -arch arm64 -dylib -platform_version macos 11 11 "$@" -o "$tmp/local-$policy.dylib" "$tmp/local.o" > "$tmp/error" 2>&1; then
		cat "$tmp/error" >&2
		echo 'rejected an earlier unrelated local target in the weak symbol section' >&2; exit 1
	fi
	"$linker" -arch arm64 -dylib -platform_version macos 11 11 "$@" -o "$tmp/duplicate-$policy.dylib" "$tmp/weak.o" "$tmp/weak.o"
	codesign -s - -f "$tmp/duplicate-$policy.dylib"
	"$tmp/probe" "$tmp/duplicate-$policy.dylib"
done
