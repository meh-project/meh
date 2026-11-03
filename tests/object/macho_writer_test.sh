#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:-$root/mehc/mehc}
tmp=$(mktemp -d /tmp/meh-macho-writer.XXXXXX)
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Mach-O writer test artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
. "$root/tests/object/source_groups.sh"
source_macho_writer=$(object_test_source "$root/tests/object/macho_writer.meh" "$tmp/source-macho_writer")
run() {
	if ! "$@" > "$tmp/command.log" 2>&1; then
		printf 'failed command: %s\n' "$*" >&2
		cat "$tmp/command.log" >&2; exit 1
	fi
}
export MEH_CACHE_DIR="$tmp/cache"
out="$tmp/objects with spaces"
mkdir -p "$out"
reader=$(sh "$root/scripts/llvm-tool.sh" llvm-readobj)
lld=$(sh "$root/scripts/llvm-tool.sh" ld64.lld)
/usr/bin/clang --version | head -1
"$reader" --version | head -1
cat > "$tmp/driver.c" <<'C'
extern int answer(void), answer_alias(void), weak(void);
extern long data, bss, common;
int main(void) {
	if (answer() != 42 || answer_alias() != 42 || weak() != 42) return 1;
	if (data != 7 || bss != 0 || common != 0) return 2;
	data = 13; bss = 17; common = 19;
	return data == 13 && bss == 17 && common == 19 ? 0 : 3;
}
C
cat > "$tmp/control.s" <<'ASM'
.build_version macos, 11, 0
.section __TEXT,__text,regular,pure_instructions
.p2align 2
.globl _answer, _answer_alias, _weak
.weak_definition _weak
_answer:
  movz w0, #42
  ret
_answer_alias = _answer
_weak = _answer
.globl _unused, _kept
_unused:
  movz w0, #99
  ret
.no_dead_strip _kept
_kept:
  movz w0, #123
  ret
.section __DATA,__data
.p2align 3
.globl _data
_data:
  .quad 7
_local = _data
.private_extern _private
_private = _data
.globl _absolute
_absolute = 42
.comm _common,8,3
.globl _bss
.zerofill __DATA,__bss,_bss,8,3
.section __DWARF,__debug_str,regular,debug
.asciz "writer"
.subsections_via_symbols
ASM
run /usr/bin/clang -target arm64-apple-macos11 -c "$tmp/control.s" -o "$out/control.o"
printf 'extern int global; int *address(void) { return &global; }\n' > "$tmp/hints.c"
run /usr/bin/clang -target arm64-apple-macos11 -O2 -c "$tmp/hints.c" -o "$out/hints.o"
for backend in '' llvm; do
	run env MEH_BACKEND="$backend" "$compiler" build "$source_macho_writer" --stdlib "$root/stdlib" --static-runtime --static-stdlib --strip never -o "$tmp/test" --force
	MEH_MACHO_OUTPUT="$out" "$tmp/test"
	run "$reader" --file-headers --sections --symbols --macho-dysymtab "$out/core.o" "$out/symbols.o" "$out/empty.o"
	cp "$tmp/command.log" "$tmp/inspection.log"
	for expected in 'Relocatable' 'MH_SUBSECTIONS_VIA_SYMBOLS' 'ThreadLocalZerofill' 'PrivateExtern' 'WeakDef' 'WeakRef' '_missing_alias' '0xFFFFFFFFFFFFFFFF'; do
		if ! grep -q "$expected" "$tmp/inspection.log"; then
			printf 'missing independent inspection result: %s\n' "$expected" >&2
			cat "$tmp/inspection.log" >&2; exit 1
		fi
	done
	run /usr/bin/otool -l "$out/core.o"
	grep -q 'LC_BUILD_VERSION' "$tmp/command.log"
	for linker in apple lld; do
		# The compiler driver provides a C control and the platform SDK; the
		# object under test has already been written directly by Meh.
		for object in core control; do
			if [ "$linker" = apple ]; then
				run /usr/bin/clang "$tmp/driver.c" "$out/$object.o" -Wl,-dead_strip -o "$out/test"
			else
				run /usr/bin/clang -fuse-ld="$lld" "$tmp/driver.c" "$out/$object.o" -Wl,-dead_strip -o "$out/test"
			fi
			"$out/test"
			run /usr/bin/nm "$out/test"
			grep -q ' _kept$' "$tmp/command.log"
			if grep -q ' _unused$' "$tmp/command.log"; then printf 'unused function survived dead stripping\n' >&2; exit 1; fi
		done
		run /usr/bin/ar rcs "$out/libanswer.a" "$out/core.o"
		if [ "$linker" = apple ]; then
			run /usr/bin/clang "$tmp/driver.c" "$out/libanswer.a" -o "$out/test"
			run /usr/bin/clang -dynamiclib "$out/core.o" -Wl,-install_name,@rpath/libanswer.dylib -o "$out/libanswer.dylib"
		else
			run /usr/bin/clang -fuse-ld="$lld" "$tmp/driver.c" "$out/libanswer.a" -o "$out/test"
			run /usr/bin/clang -fuse-ld="$lld" -dynamiclib "$out/core.o" -Wl,-install_name,@rpath/libanswer.dylib -o "$out/libanswer.dylib"
		fi
		"$out/test"
		run /usr/bin/clang "$tmp/driver.c" -L "$out" -lanswer -Wl,-rpath,"$out" -o "$out/test"
		"$out/test"
	done
done
printf 'Mach-O writer: both backends, independent inspection, Apple ld/LLD, archives and dylibs passed\n'
