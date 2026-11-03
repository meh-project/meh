#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: macho_weak_visibility_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
objdump=${MEH_LLVM_PREFIX:-/opt/homebrew/opt/llvm}/bin/llvm-objdump
[ -x "$objdump" ] || objdump=$(command -v llvm-objdump)
tmp=$(mktemp -d /tmp/meh-macho-weak-visibility.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Weak-visibility artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
. "$root/tests/object/source_groups.sh"
source_macho_weak_visibility=$(object_test_source "$root/tests/object/macho_weak_visibility.meh" "$tmp/source-macho_weak_visibility")
cat > "$tmp/public.s" <<'ASM'
.text
.p2align 2
.globl _value
.weak_definition _value
_value: mov w0, #42
 ret
.subsections_via_symbols
ASM
sed 's/#42/#7/; /^\.weak_definition /a\
.private_extern _value' "$tmp/public.s" > "$tmp/private.s"
sed 's/#7/#11/' "$tmp/private.s" > "$tmp/private-second.s"
sed '/^\.weak_definition /d; s/#42/#91/' "$tmp/public.s" > "$tmp/strong-public.s"
sed 's/#91/#93/; /^\.globl /a\
.private_extern _value' "$tmp/strong-public.s" > "$tmp/strong-private.s"
cp "$tmp/private.s" "$tmp/private-retained.s"
printf '.no_dead_strip _value\n' >> "$tmp/private-retained.s"
sed 's/_value: mov/.globl _alias\n_value:\n_alias: mov/' "$tmp/private.s" > "$tmp/private-alias.s"
cat > "$tmp/caller.s" <<'ASM'
.text
.p2align 2
.globl _call_value, _address_value
_call_value: b _value
_address_value:
 adrp x0, _value@GOTPAGE
 ldr x0, [x0, _value@GOTPAGEOFF]
 ret
.data
.p2align 3
.globl _value_pointer
_value_pointer: .quad _value
.subsections_via_symbols
ASM
cat "$tmp/private.s" "$tmp/caller.s" > "$tmp/private-same.s"
sed 's/\.weak_definition/\.weak_def_can_be_hidden/; s/#42/#17/' "$tmp/public.s" > "$tmp/auto.s"
sed 's/#17/#23/' "$tmp/auto.s" > "$tmp/auto-second.s"
sed 's/#17/#19/; /^\.weak_def_can_be_hidden /a\
.private_extern _value' "$tmp/auto.s" > "$tmp/auto-private.s"
cat "$tmp/auto.s" "$tmp/caller.s" > "$tmp/auto-same.s"
cp "$tmp/auto.s" "$tmp/auto-retained.s"
printf '.no_dead_strip _value\n' >> "$tmp/auto-retained.s"
sed 's/_value: mov/.globl _alias\n_value:\n_alias: mov/' "$tmp/auto.s" > "$tmp/auto-alias.s"
cat "$tmp/public.s" > "$tmp/pull.s"
cat >> "$tmp/pull.s" <<'ASM'
.text
.globl _pull_in
_pull_in: mov w0, #3
 ret
ASM
sed 's/\.weak_definition/\.weak_def_can_be_hidden/; s/#42/#17/' "$tmp/pull.s" > "$tmp/auto-pull.s"
cat > "$tmp/pull-reference.s" <<'ASM'
.data
.p2align 3
.globl _pull_reference
_pull_reference: .quad _pull_in
.subsections_via_symbols
ASM
cat > "$tmp/distance.s" <<'ASM'
.data
.p2align 3
.globl _base, _distance
_base: .quad 0
_distance: .quad _value - _base
.subsections_via_symbols
ASM
cat > "$tmp/anchor.s" <<'ASM'
.text
.p2align 2
.globl _anchor
_anchor: mov w0, #9
 ret
.subsections_via_symbols
ASM
for source in public private private-second strong-public strong-private private-retained private-alias private-same caller pull pull-reference distance anchor auto auto-second auto-private auto-same auto-retained auto-alias auto-pull; do
	/usr/bin/clang -target arm64-apple-macos15 -c "$tmp/$source.s" -o "$tmp/$source.o"
done
/usr/bin/ar rcs "$tmp/public.a" "$tmp/pull.o"
/usr/bin/ar rcs "$tmp/private.a" "$tmp/private.o"
/usr/bin/ar rcs "$tmp/auto.a" "$tmp/auto-pull.o"
cat > "$tmp/cpp-public-address.cc" <<'CPP'
extern "C" {
__attribute__((noinline)) inline int value(void) { return 17; }
using function = int (*)(void);
int call_value(void) { return value(); }
function address_value(void) { return &value; }
function value_pointer = &value;
}
CPP
# Taking the inline function's address makes Clang emit an ordinary public
# weak definition. A call-only inline function may be hidden instead.
cat > "$tmp/auto-cpp.cc" <<'CPP'
extern "C" {
__attribute__((noinline)) inline int value(void) { return 17; }
int call_value(void) { return value(); }
}
CPP
for source in auto-cpp cpp-public-address; do
	/usr/bin/clang++ -target arm64-apple-macos15 -O1 -fno-exceptions -fno-rtti -fno-unwind-tables -fno-asynchronous-unwind-tables -c "$tmp/$source.cc" -o "$tmp/$source.o"
done
sed 's/#42/#71/' "$tmp/public.s" > "$tmp/preload-weak.s"
sed '/^\.weak_definition /d; s/#42/#99/' "$tmp/public.s" > "$tmp/preload-strong.s"
for kind in weak strong; do
	/usr/bin/clang -target arm64-apple-macos15 -c "$tmp/preload-$kind.s" -o "$tmp/preload-$kind.o"
done
/usr/bin/clang -target arm64-apple-macos15 -dynamiclib "$tmp/preload-weak.o" -Wl,-no_fixup_chains -o "$tmp/preload-weak.dylib"
/usr/bin/clang -target arm64-apple-macos15 -dynamiclib "$tmp/preload-strong.o" "$tmp/preload-weak.dylib" -Wl,-no_fixup_chains -o "$tmp/preload-strong.dylib"
scenarios='private private-private private-public public-private private-strong-public strong-public-private public-strong-private strong-private-public private-dead private-retained private-same same-public public-same private-alias alias-public force-public force-private lazy-public pull-public private-subtraction'
scenarios="$scenarios auto auto-same auto-dead auto-retained auto-public public-auto auto-private private-auto auto-auto-second auto-second-auto auto-private-auto auto-auto-private private-auto-private auto-private-private auto-strong-public strong-public-auto auto-strong-private strong-private-auto auto-alias auto-alias-public force-auto-public force-public-auto lazy-auto-public pull-auto-public auto-cpp"
scenarios="$scenarios cpp-public-address"
for scenario in $scenarios; do
	for mode in full live; do
		set -- "$tmp/private.o"; caller=yes
		case "$scenario" in
			private-private) set -- "$@" "$tmp/private-second.o" ;;
			private-public) set -- "$@" "$tmp/public.o" ;;
			public-private) set -- "$tmp/public.o" "$tmp/private.o" ;;
			private-strong-public) set -- "$@" "$tmp/strong-public.o" ;;
			strong-public-private) set -- "$tmp/strong-public.o" "$tmp/private.o" ;;
			public-strong-private) set -- "$tmp/public.o" "$tmp/strong-private.o" ;;
			strong-private-public) set -- "$tmp/strong-private.o" "$tmp/public.o" ;;
			private-dead) caller=no ;;
			private-retained) set -- "$tmp/private-retained.o"; caller=no ;;
			private-same) set -- "$tmp/private-same.o"; caller=no ;;
			same-public) set -- "$tmp/private-same.o" "$tmp/public.o"; caller=no ;;
			public-same) set -- "$tmp/public.o" "$tmp/private-same.o"; caller=no ;;
			private-alias) set -- "$tmp/private-alias.o" ;;
			alias-public) set -- "$tmp/private-alias.o" "$tmp/public.o" ;;
			force-public) set -- "$tmp/private.o" -Wl,-force_load,"$tmp/public.a" ;;
			force-private) set -- "$tmp/public.o" -Wl,-force_load,"$tmp/private.a" ;;
			lazy-public) set -- "$tmp/private.o" "$tmp/public.a" ;;
			pull-public) set -- "$tmp/private.o" "$tmp/pull-reference.o" "$tmp/public.a" ;;
			private-subtraction) set -- "$tmp/private.o" "$tmp/distance.o" ;;
			auto) set -- "$tmp/auto.o" ;;
			auto-same) set -- "$tmp/auto-same.o"; caller=no ;;
			auto-cpp) set -- "$tmp/auto-cpp.o"; caller=no ;;
			cpp-public-address) set -- "$tmp/cpp-public-address.o"; caller=no ;;
			auto-dead) set -- "$tmp/auto.o"; caller=no ;;
			auto-retained) set -- "$tmp/auto-retained.o"; caller=no ;;
			auto-public) set -- "$tmp/auto.o" "$tmp/public.o" ;;
			public-auto) set -- "$tmp/public.o" "$tmp/auto.o" ;;
			auto-private) set -- "$tmp/auto.o" "$tmp/private.o" ;;
			private-auto) set -- "$tmp/private.o" "$tmp/auto.o" ;;
			auto-auto-second) set -- "$tmp/auto.o" "$tmp/auto-second.o" ;;
			auto-second-auto) set -- "$tmp/auto-second.o" "$tmp/auto.o" ;;
			auto-private-auto) set -- "$tmp/auto-private.o" "$tmp/auto.o" ;;
			auto-auto-private) set -- "$tmp/auto.o" "$tmp/auto-private.o" ;;
			private-auto-private) set -- "$tmp/private.o" "$tmp/auto-private.o" ;;
			auto-private-private) set -- "$tmp/auto-private.o" "$tmp/private.o" ;;
			auto-strong-public) set -- "$tmp/auto.o" "$tmp/strong-public.o" ;;
			strong-public-auto) set -- "$tmp/strong-public.o" "$tmp/auto.o" ;;
			auto-strong-private) set -- "$tmp/auto.o" "$tmp/strong-private.o" ;;
			strong-private-auto) set -- "$tmp/strong-private.o" "$tmp/auto.o" ;;
			auto-alias) set -- "$tmp/auto-alias.o" ;;
			auto-alias-public) set -- "$tmp/auto-alias.o" "$tmp/public.o" ;;
			force-auto-public) set -- "$tmp/auto.o" -Wl,-force_load,"$tmp/public.a" ;;
			force-public-auto) set -- "$tmp/public.o" -Wl,-force_load,"$tmp/auto.a" ;;
			lazy-auto-public) set -- "$tmp/auto.o" "$tmp/public.a" ;;
			pull-auto-public) set -- "$tmp/auto.o" "$tmp/pull-reference.o" "$tmp/public.a" ;;
		esac
		if [ "$caller" = yes ]; then set -- "$@" "$tmp/caller.o"; fi
		if [ "$mode" = live ]; then set -- "$@" -Wl,-dead_strip; fi
		/usr/bin/clang -target arm64-apple-macos15 -dynamiclib "$@" "$tmp/anchor.o" -Wl,-no_fixup_chains -o "$tmp/$scenario.$mode.apple.dylib"
	done
done
cat > "$tmp/probe.c" <<'C'
#include <dlfcn.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
typedef int (*function)(void);
int main(int argc, char **argv) {
	if (argc != 5) return 1;
	if (argv[2][0] != '-' && !dlopen(argv[2], RTLD_NOW | RTLD_GLOBAL)) { fprintf(stderr, "%s\n", dlerror()); return 2; }
	void *image = dlopen(argv[1], RTLD_NOW | RTLD_GLOBAL);
	if (!image) { fprintf(stderr, "%s\n", dlerror()); return 3; }
	function anchor = dlsym(image, "anchor");
	if (!anchor || anchor() != 9) return 4;
	if (strcmp(argv[4], "private-dead") == 0 || strcmp(argv[4], "private-retained") == 0 || strcmp(argv[4], "auto-dead") == 0 || strcmp(argv[4], "auto-retained") == 0) return 0;
	function call = dlsym(image, "call_value");
	if (strcmp(argv[4], "auto-cpp") == 0) return !call || call() != atoi(argv[3]) ? 5 : 0;
	function (*address)(void) = dlsym(image, "address_value");
	function *pointer = dlsym(image, "value_pointer");
	int expected = atoi(argv[3]);
	if (!call || !address || !pointer || !*pointer || !address() || call() != expected || address()() != expected || (*pointer)() != expected || *pointer != address()) return 5;
	function alias = dlsym(image, "alias");
	if (alias && alias() != (strncmp(argv[4], "auto-alias", 10) == 0 ? 17 : 7)) return 6;
	uintptr_t *distance = dlsym(image, "distance"), *base = dlsym(image, "base");
	if (distance && (!base || *distance != (uintptr_t)address() - (uintptr_t)base)) return 7;
	return 0;
}
C
/usr/bin/clang -Wall -Wextra -Werror "$tmp/probe.c" -o "$tmp/probe"
export MEH_CACHE_DIR="$tmp/cache" MEH_WEAK_VISIBILITY_DIR="$tmp"
for backend in '' llvm; do
	MEH_BACKEND="$backend" "$compiler" build "$source_macho_weak_visibility" --stdlib "$root/stdlib" --static-runtime --static-stdlib --strip never --force -o "$tmp/generator"
	"$tmp/generator"
	for scenario in $scenarios; do
		kind=private; value=7
		case "$scenario" in
			private-public|public-private|same-public|public-same|alias-public|force-public|force-private|pull-public) kind=weak; value=42 ;;
			private-strong-public|strong-public-private) kind=strong; value=91 ;;
			public-strong-private|strong-private-public) value=93 ;;
			auto|auto-same|auto-dead|auto-retained|auto-auto-second|auto-alias|lazy-auto-public|auto-cpp) value=17 ;;
			auto-auto-private|auto-private-auto|auto-private-private) value=19 ;;
			auto-second-auto) value=23 ;;
			auto-public|public-auto|auto-alias-public|force-auto-public|force-public-auto|pull-auto-public) kind=weak; value=42 ;;
			auto-strong-public|strong-public-auto) kind=strong; value=91 ;;
			auto-strong-private|strong-private-auto) value=93 ;;
			cpp-public-address) kind=weak; value=17 ;;
		esac
		for mode in full live; do
			for control in apple meh command; do
				image="$tmp/$scenario.$mode.$control.dylib"
				xcrun dyld_info -validate_only "$image" > "$tmp/validation" 2>&1 || { cat "$tmp/validation" >&2; exit 1; }
				xcrun dyld_info -exports "$image" > "$tmp/exports"
				awk '$2 == "_value" { print $2, $3 }' "$tmp/exports" > "$tmp/$control.exports"
				"$objdump" --macho --weak-bind "$image" > "$tmp/table"
				awk '$1 ~ /^__/ { print $5, $6 }' "$tmp/table" | LC_ALL=C sort -u > "$tmp/$control.weak"
				ruby -e 'puts(File.binread(ARGV.fetch(0)).unpack1("@24V") & 0x18000)' "$image" > "$tmp/$control.flags"
				/usr/bin/codesign -s - -f "$image"
				for preload in - "$tmp/preload-weak.dylib" "$tmp/preload-strong.dylib"; do
					expected=$value
					if [ "$kind" = weak ]; then case "$preload" in *preload-weak.dylib) expected=71 ;; *preload-strong.dylib) expected=99 ;; esac; fi
					"$tmp/probe" "$image" "$preload" "$expected" "$scenario" || { echo "$scenario $mode $control $preload failed" >&2; exit 1; }
				done
				case "$scenario" in private-dead|private-retained|auto-dead|auto-retained)
					"$objdump" --macho --disassemble "$image" > "$tmp/code"
					immediate=7; case "$scenario" in auto-*) immediate=11 ;; esac
					case "$scenario:$mode" in *-dead:live)
						if grep -Eq "mov[[:space:]]+w0, #0x$immediate\$" "$tmp/code"; then echo 'unused hidden weak body survived' >&2; exit 1; fi ;;
						*) grep -Eq "mov[[:space:]]+w0, #0x$immediate\$" "$tmp/code" ;;
					esac
					;;
				esac
				printf 'weak visibility: %s %s %s passed\n' "$scenario" "$mode" "$control"
			done
			: > "$tmp/expected.exports"
			case "$kind" in weak) printf '_value [weak-def]\n' > "$tmp/expected.exports" ;; strong) printf '_value \n' > "$tmp/expected.exports" ;; esac
			diff -u "$tmp/expected.exports" "$tmp/apple.exports"
			for control in meh command; do
				for part in exports weak flags; do diff -u "$tmp/apple.$part" "$tmp/$control.$part"; done
			done
		done
	done
done
printf 'Mach-O weak visibility controls passed on both backends\n'
