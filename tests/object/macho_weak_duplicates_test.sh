#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: macho_weak_duplicates_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
objdump=${MEH_LLVM_PREFIX:-/opt/homebrew/opt/llvm}/bin/llvm-objdump
[ -x "$objdump" ] || objdump=$(command -v llvm-objdump)
tmp=$(mktemp -d /tmp/meh-macho-weak-duplicates.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Weak-duplicate artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
. "$root/tests/object/source_groups.sh"
source_macho_weak_duplicates=$(object_test_source "$root/tests/object/macho_weak_duplicates.meh" "$tmp/source-macho_weak_duplicates")
cat > "$tmp/first.s" <<'EOF'
.text
.p2align 2
.globl _answer, _from_first
.weak_definition _answer
_answer: mov w0, #42
 ret
_from_first: b _answer
.data
.p2align 3
.globl _data, _first_pointer
.weak_definition _data
_data: .quad 23
_first_pointer: .quad _data
.subsections_via_symbols
EOF
sed -e 's/#42/#7/' -e 's/\.quad 23/.quad 9/' -e 's/_from_first/_from_second/' -e 's/_first_pointer/_second_pointer/' "$tmp/first.s" > "$tmp/second.s"
cat >> "$tmp/second.s" <<'EOF'
.text
.globl _private_unused
.private_extern _private_unused
_private_unused: mov w0, #0x1234
 ret
.no_dead_strip _answer, _data
EOF
sed 's/_data: .quad 23/.zerofill __DATA,__bss,_data,8,3/' "$tmp/first.s" > "$tmp/first-zero.s"
sed 's/_data: .quad 9/.zerofill __DATA,__bss,_data,8,3/' "$tmp/second.s" > "$tmp/second-zero.s"
cat > "$tmp/strong.s" <<'EOF'
.text
.globl _answer
_answer: mov w0, #91
 ret
.data
.p2align 3
.globl _data
_data: .quad 93
.subsections_via_symbols
EOF
sed 's/_answer: mov w0, #7/_answer: b _missing_from_loser/' "$tmp/second.s" > "$tmp/missing.s"
cp "$tmp/second.s" "$tmp/private-missing.s"
cat >> "$tmp/private-missing.s" <<'EOF'
.text
.globl _private_missing
.private_extern _private_missing
_private_missing: b _missing_from_private
EOF
sed 's/_answer: mov w0, #7/.globl _alias\n_answer:\n_alias: mov w0, #7/' "$tmp/second.s" > "$tmp/alias.s"
cat > "$tmp/caller.s" <<'EOF'
.text
.p2align 2
.globl _get_answer, _get_data
_get_answer:
 adrp x0, _answer@GOTPAGE
 ldr x0, [x0, _answer@GOTPAGEOFF]
 ret
_get_data:
 adrp x0, _data@GOTPAGE
 ldr x0, [x0, _data@GOTPAGEOFF]
 ret
.data
.p2align 3
.globl _function_pointer
_function_pointer: .quad _answer
.subsections_via_symbols
EOF
cat > "$tmp/literal.s" <<'EOF'
.section __TEXT,__literal16,16byte_literals
.p2align 4
.globl _literal_keep
_literal_keep: .long 1,2,3,4
EOF
for name in first second first-zero second-zero strong missing private-missing alias caller literal; do
	/usr/bin/clang -target arm64-apple-macos15 -c "$tmp/$name.s" -o "$tmp/$name.o"
done
/usr/bin/ar rcs "$tmp/second.a" "$tmp/second.o"
for variant in first reverse strong strongfirst forcefirst forcelast zerofill literal alias missing private-missing; do
	for mode in full live; do
		set -- "$tmp/first.o" "$tmp/second.o"
		case "$variant" in
		reverse) set -- "$tmp/second.o" "$tmp/first.o" ;;
		strong) set -- "$@" "$tmp/strong.o" ;;
		strongfirst) set -- "$tmp/strong.o" "$@" ;;
		forcefirst) set -- -Wl,-force_load,"$tmp/second.a" "$tmp/first.o" ;;
		forcelast) set -- "$tmp/first.o" -Wl,-force_load,"$tmp/second.a" ;;
		zerofill) set -- "$tmp/first-zero.o" "$tmp/second-zero.o" ;;
		literal) set -- "$@" "$tmp/literal.o" ;;
		missing|private-missing|alias) set -- "$tmp/first.o" "$tmp/$variant.o" ;;
		esac
		if [ "$mode" = live ]; then set -- "$@" -Wl,-dead_strip; fi
		if ! /usr/bin/clang -dynamiclib "$tmp/caller.o" "$@" -Wl,-no_fixup_chains -o "$tmp/$variant.$mode.apple.dylib" > "$tmp/apple.log" 2>&1; then
			if [ "$mode" = full ] && { [ "$variant" = missing ] || [ "$variant" = private-missing ]; }; then grep -q '_missing' "$tmp/apple.log"; continue; fi
			cat "$tmp/apple.log" >&2; exit 1
		fi
		if [ "$mode" = full ] && { [ "$variant" = missing ] || [ "$variant" = private-missing ]; }; then echo 'Apple unexpectedly ignored a full-link undefined declaration' >&2; exit 1; fi
	done
done
cat > "$tmp/probe.c" <<'EOF'
#include <dlfcn.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
typedef int (*function)(void);
int main(int argc, char **argv) {
 if (argc != 4) return 1;
 void *h = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
 if (!h) { fprintf(stderr, "%s\n", dlerror()); return 2; }
 function first = dlsym(h, "from_first"), second = dlsym(h, "from_second");
 function (*get_answer)(void) = dlsym(h, "get_answer");
 uintptr_t *(*get_data)(void) = dlsym(h, "get_data");
 uintptr_t **first_pointer = dlsym(h, "first_pointer"), **second_pointer = dlsym(h, "second_pointer");
 function *function_pointer = dlsym(h, "function_pointer");
 function alias = dlsym(h, "alias");
 if (alias && alias() != 7) return 6;
 uint32_t *literal = dlsym(h, "literal_keep");
 if (literal && (literal[0] != 1 || literal[1] != 2 || literal[2] != 3 || literal[3] != 4)) return 5;
 if (!first || !second || !get_answer || !get_data || !first_pointer || !second_pointer || !function_pointer) return 3;
 function answer = get_answer(); uintptr_t *data = get_data();
 if (!answer || !data || first() != atoi(argv[2]) || second() != atoi(argv[2]) || answer() != atoi(argv[2]) ||
     *function_pointer != answer || *first_pointer != data || *second_pointer != data || *data != (uintptr_t)atoi(argv[3])) return 4;
 return 0;
}
EOF
/usr/bin/clang -Wall -Wextra -Werror "$tmp/probe.c" -o "$tmp/probe"
export MEH_CACHE_DIR="$tmp/cache" MEH_WEAK_DUPLICATE_DIR="$tmp"
for backend in '' llvm; do
	MEH_BACKEND="$backend" "$compiler" build "$source_macho_weak_duplicates" --stdlib "$root/stdlib" --static-runtime --static-stdlib --strip never --force -o "$tmp/generator"
	"$tmp/generator"
	for variant in first reverse strong strongfirst forcefirst forcelast zerofill literal alias missing private-missing; do
		for mode in full live; do
			if [ "$mode" = full ] && { [ "$variant" = missing ] || [ "$variant" = private-missing ]; }; then continue; fi
			answer=42; data=23
			case "$variant" in reverse|forcefirst) answer=7; data=9 ;; strong|strongfirst) answer=91; data=93 ;; zerofill) data=0 ;; esac
			for control in apple meh command; do
				image="$tmp/$variant.$mode.$control.dylib"
				xcrun dyld_info -validate_only "$image" > "$tmp/validation" 2>&1 || { cat "$tmp/validation" >&2; exit 1; }
				/usr/bin/codesign -s - -f "$image"
				"$tmp/probe" "$image" "$answer" "$data" || { echo "$variant $mode $control binding failed" >&2; exit 1; }
				if [ "$variant" = literal ]; then xcrun dyld_info -exports "$image" | grep -q '_literal_keep'; fi
				ruby - "$image" "$variant" <<'RUBY'
bytes = File.binread(ARGV.fetch(0))
sizes = Hash.new(0)
at = 32
bytes.unpack1('@16V').times do
  cmd, size = bytes.byteslice(at, 8).unpack('V2')
  if cmd == 0x19
    count = bytes.unpack1("@#{at + 64}V")
    count.times do |index|
      section = at + 72 + index * 80
      name = bytes.byteslice(section, 16).split("\0", 2).first
      sizes[name] += bytes.unpack1("@#{section + 40}Q<")
    end
  end
  at += size
end
zero = ARGV.fetch(1) == 'zerofill'
raise 'losing weak data storage survived' unless sizes['__data'] == (zero ? 24 : 32) && sizes['__bss'] == (zero ? 8 : 0)
RUBY
				"$objdump" --macho --weak-bind "$image" > "$tmp/table"
				awk '$1 ~ /^__/ { print $5, $6 }' "$tmp/table" | LC_ALL=C sort -u > "$tmp/$control.weak"
				"$objdump" --macho --disassemble "$image" > "$tmp/disassembly"
				if [ "$answer" != 7 ] && [ "$variant" != alias ] && grep -Eq 'mov[[:space:]]+w0, #0x7$' "$tmp/disassembly"; then echo 'losing weak body survived' >&2; exit 1; fi
				if [ "$answer" != 42 ] && grep -Eq 'mov[[:space:]]+w0, #0x2a$' "$tmp/disassembly"; then echo 'losing weak body survived' >&2; exit 1; fi
				if [ "$mode" = full ]; then grep -Eq 'mov[[:space:]]+w0, #0x1234$' "$tmp/disassembly"
				elif grep -Eq 'mov[[:space:]]+w0, #0x1234$' "$tmp/disassembly"; then echo 'unused private body survived dead stripping' >&2; exit 1; fi
				printf 'weak duplicate: %s %s %s passed\n' "$variant" "$mode" "$control"
			done
			diff -u "$tmp/apple.weak" "$tmp/meh.weak"
			diff -u "$tmp/apple.weak" "$tmp/command.weak"
		done
	done
done
