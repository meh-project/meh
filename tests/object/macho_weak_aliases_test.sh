#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: macho_weak_aliases_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
objdump=${MEH_LLVM_PREFIX:-/opt/homebrew/opt/llvm}/bin/llvm-objdump
[ -x "$objdump" ] || objdump=$(command -v llvm-objdump)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-macho-weak-aliases.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Weak-alias artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
. "$root/tests/object/source_groups.sh"
source_macho_weak_aliases=$(object_test_source "$root/tests/object/macho_weak_aliases.meh" "$tmp/source-macho_weak_aliases")
cat > "$tmp/section.s" <<'EOF'
.text
.p2align 2
.globl _answer, _use_local, _get_local
.globl _alias
.weak_definition _answer
_answer:
_alias:
local_alias: mov w0, #7
 ret
_use_local: b local_alias
_get_local:
 adrp x0, local_alias@GOTPAGE
 ldr x0, [x0, local_alias@GOTPAGEOFF]
 ret
.data
.p2align 3
.globl _local_pointer
_local_pointer: .quad local_alias
.globl _alias_pointer
_alias_pointer: .quad _alias
.no_dead_strip _answer
.subsections_via_symbols
EOF
sed -e '/^\.globl _alias$/d' -e '/^_alias:/d' -e '/_alias_pointer/d' "$tmp/section.s" > "$tmp/local.s"
sed -e 's/_alias/_weak_alias/g' -e '/^\.globl _weak_alias$/a\
.weak_definition _weak_alias' "$tmp/section.s" > "$tmp/weak-alias.s"
ruby - "$tmp" <<'RUBY'
dir = ARGV.fetch(0)
source = File.read("#{dir}/section.s").sub("_alias:\n", '')
source = source.sub("local_alias: mov w0, #7\n ret", "local_alias: b Lbody\n.alt_entry _alias\n_alias: mov w0, #7\n ret\nLbody: mov w0, #7\n ret")
File.write("#{dir}/alternate.s", source)
RUBY
cat > "$tmp/first.s" <<'EOF'
.text
.globl _answer
.weak_definition _answer
_answer: mov w0, #42
 ret
.subsections_via_symbols
EOF
sed 's/#42/#7/' "$tmp/first.s" > "$tmp/loser.s"
sed -e '/^\.weak_definition /d' -e 's/#42/#91/' "$tmp/first.s" > "$tmp/strong.s"
cat > "$tmp/indirect.s" <<'EOF'
.globl _indirect_alias
_indirect_alias = _answer
.text
.globl _use_indirect, _get_indirect
_use_indirect: b _indirect_alias
_get_indirect:
 adrp x0, _indirect_alias@GOTPAGE
 ldr x0, [x0, _indirect_alias@GOTPAGEOFF]
 ret
.data
.p2align 3
.globl _indirect_pointer
_indirect_pointer: .quad _indirect_alias
.subsections_via_symbols
EOF
cat > "$tmp/private-dead.s" <<'EOF'
.text
.globl _answer, _private_alias
.private_extern _private_alias
.weak_definition _answer
_answer:
_private_alias: mov w0, #7
 ret
.no_dead_strip _answer
.subsections_via_symbols
EOF
cp "$tmp/private-dead.s" "$tmp/private-retained.s"
printf '.no_dead_strip _private_alias\n' >> "$tmp/private-retained.s"
sed -e 's/\.globl _answer, _private_alias/.globl _answer/' -e '/^\.private_extern /d' -e 's/_private_alias/local_alias/g' "$tmp/private-dead.s" > "$tmp/local-unused.s"
cat > "$tmp/caller.s" <<'EOF'
.text
.globl _get_weak, _call_weak
_get_weak:
 adrp x0, _answer@GOTPAGE
 ldr x0, [x0, _answer@GOTPAGEOFF]
 ret
_call_weak: b _answer
.data
.p2align 3
.globl _weak_pointer
_weak_pointer: .quad _answer
.subsections_via_symbols
EOF
cat > "$tmp/preload.s" <<'EOF'
.text
.globl _answer, _weak_alias
.weak_definition _answer, _weak_alias
_answer: mov w0, #71
 ret
_weak_alias: mov w0, #99
 ret
.subsections_via_symbols
EOF
for name in section local weak-alias first loser strong indirect private-dead private-retained alternate local-unused caller preload; do
	/usr/bin/clang -target arm64-apple-macos15 -c "$tmp/$name.s" -o "$tmp/$name.o"
done
/usr/bin/clang -dynamiclib "$tmp/preload.o" -o "$tmp/preload.dylib"
for scenario in single duplicate strong local local-duplicate local-strong indirect indirect-duplicate indirect-strong weak-alias weak-alias-strong private-dead private-retained private-single alternate alternate-duplicate local-unused; do
	for mode in full live; do
		set -- "$tmp/section.o"
		case "$scenario" in
		duplicate) set -- "$tmp/first.o" "$tmp/section.o" ;;
		strong) set -- "$@" "$tmp/strong.o" ;;
		local) set -- "$tmp/local.o" ;;
		local-duplicate) set -- "$tmp/first.o" "$tmp/local.o" ;;
		local-strong) set -- "$tmp/local.o" "$tmp/strong.o" ;;
		indirect) set -- "$tmp/first.o" "$tmp/indirect.o" ;;
		indirect-duplicate) set -- "$tmp/first.o" "$tmp/loser.o" "$tmp/indirect.o" ;;
		indirect-strong) set -- "$tmp/first.o" "$tmp/indirect.o" "$tmp/strong.o" ;;
		weak-alias) set -- "$tmp/first.o" "$tmp/weak-alias.o" ;;
		weak-alias-strong) set -- "$tmp/weak-alias.o" "$tmp/strong.o" ;;
		private-dead|private-retained) set -- "$tmp/first.o" "$tmp/$scenario.o" ;;
		private-single) set -- "$tmp/private-dead.o" ;;
		alternate) set -- "$tmp/alternate.o" ;;
		alternate-duplicate) set -- "$tmp/first.o" "$tmp/alternate.o" ;;
		local-unused) set -- "$tmp/first.o" "$tmp/local-unused.o" ;;
		esac
		if [ "$mode" = live ]; then set -- "$@" -Wl,-dead_strip; fi
		/usr/bin/clang -dynamiclib "$@" "$tmp/caller.o" -Wl,-no_fixup_chains -o "$tmp/$scenario.$mode.apple.dylib"
	done
done
cat > "$tmp/probe.c" <<'EOF'
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
typedef int (*function)(void);
int main(int argc, char **argv) {
 if (argc != 6) return 1;
 int preload = argv[2][0] != '-';
 if (preload && !dlopen(argv[2], RTLD_NOW | RTLD_GLOBAL)) { fprintf(stderr, "%s\n", dlerror()); return 2; }
 void *h = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
 if (!h) { fprintf(stderr, "%s\n", dlerror()); return 3; }
 int original = atoi(argv[3]), expected = preload && original != 91 ? 71 : original;
 int local_weak = !strcmp(argv[5], "single") || !strcmp(argv[5], "local") || !strcmp(argv[5], "private-single") || !strcmp(argv[5], "alternate");
 function (*get_weak)(void) = dlsym(h, "get_weak");
 function call_weak = dlsym(h, "call_weak");
 function *weak = dlsym(h, "weak_pointer");
 if (!get_weak || !call_weak || !weak || !*weak || !get_weak() || call_weak() != (local_weak ? original : expected) || get_weak()() != (local_weak ? original : expected) ||
     (!local_weak && *weak != get_weak()) || (*weak)() != expected) return 4;
 const char *kind = argv[4];
 if (!strcmp(kind, "section") || !strcmp(kind, "local") || !strcmp(kind, "weak-alias")) {
  function local = dlsym(h, "use_local"); function *pointer = dlsym(h, "local_pointer");
  function (*get_local)(void) = dlsym(h, "get_local");
  if (!local || !pointer || !*pointer || !get_local || local() != 7 || (*pointer)() != 7 || get_local() != *pointer) return 5;
 }
 if (!strcmp(kind, "section")) {
  function alias = dlsym(h, "alias"), *pointer = dlsym(h, "alias_pointer");
  if (!alias || !pointer || *pointer != alias || alias() != 7) return 6;
 }
 if (!strcmp(kind, "weak-alias")) {
  function *alias = dlsym(h, "weak_alias_pointer");
  if (!alias || !*alias || (*alias)() != (preload ? 99 : 7)) return 7;
 }
 if (!strcmp(kind, "indirect")) {
  function alias = dlsym(h, "indirect_alias"), use = dlsym(h, "use_indirect"), *pointer = dlsym(h, "indirect_pointer");
  function (*get_indirect)(void) = dlsym(h, "get_indirect");
  if (!alias || !use || !pointer || !get_indirect || alias() != original || use() != expected || *pointer != *weak || get_indirect() != *weak) return 8;
 }
 return 0;
}
EOF
/usr/bin/clang -Wall -Wextra -Werror "$tmp/probe.c" -o "$tmp/probe"
export MEH_CACHE_DIR="$tmp/cache" MEH_WEAK_ALIAS_DIR="$tmp"
for backend in '' llvm; do
	MEH_BACKEND="$backend" "$compiler" build "$source_macho_weak_aliases" --stdlib "$root/stdlib" --static-runtime --static-stdlib --strip never --force -o "$tmp/generator"
	"$tmp/generator"
	for scenario in single duplicate strong local local-duplicate local-strong indirect indirect-duplicate indirect-strong weak-alias weak-alias-strong private-dead private-retained private-single alternate alternate-duplicate local-unused; do
		original=42; kind=section
		case "$scenario" in single|local|private-single|alternate) original=7 ;; *strong) original=91 ;; esac
		case "$scenario" in local-unused) kind=private ;; local*) kind=local ;; indirect*) kind=indirect ;; weak-alias*) kind=weak-alias ;; private*) kind=private ;; esac
		for mode in full live; do
			for control in apple meh command; do
				image="$tmp/$scenario.$mode.$control.dylib"
				xcrun dyld_info -validate_only "$image" > "$tmp/validation" 2>&1 || { cat "$tmp/validation" >&2; exit 1; }
				/usr/bin/codesign -s - -f "$image"
				for preload in - "$tmp/preload.dylib"; do
					"$tmp/probe" "$image" "$preload" "$original" "$kind" "$scenario" || { echo "$scenario $mode $control $preload failed" >&2; exit 1; }
				done
				"$objdump" --macho --weak-bind "$image" > "$tmp/table"
				awk '$1 ~ /^__/ { print $5, $6 }' "$tmp/table" | LC_ALL=C sort -u > "$tmp/$control.weak"
				xcrun dyld_info -exports "$image" > "$tmp/exports"
				if [ "$kind" = indirect ]; then
					grep '_indirect_alias' "$tmp/exports" > "$tmp/alias-export"
					if grep -q '\[weak-def\]' "$tmp/alias-export"; then echo 'indirect strong alias became weak' >&2; exit 1; fi
				fi
				if [ "$kind" = weak-alias ]; then grep -q '_weak_alias.*\[weak-def\]' "$tmp/exports"; fi
				if [ "$kind" = private ]; then
					"$objdump" --macho --disassemble "$image" > "$tmp/code"
					if [ "$scenario:$mode" = private-dead:live ] || [ "$scenario:$mode" = local-unused:live ]; then
						if grep -Eq 'mov[[:space:]]+w0, #0x7$' "$tmp/code"; then echo 'unused private alias kept losing body' >&2; exit 1; fi
					else grep -Eq 'mov[[:space:]]+w0, #0x7$' "$tmp/code"; fi
				fi
				printf 'weak alias: %s %s %s passed\n' "$scenario" "$mode" "$control"
			done
			diff -u "$tmp/apple.weak" "$tmp/meh.weak"
			diff -u "$tmp/apple.weak" "$tmp/command.weak"
		done
	done
done
