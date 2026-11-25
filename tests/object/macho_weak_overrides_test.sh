#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: macho_weak_overrides_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
objdump=${MEH_LLVM_PREFIX:-/opt/homebrew/opt/llvm}/bin/llvm-objdump
[ -x "$objdump" ] || objdump=$(command -v llvm-objdump)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-macho-weak-overrides.XXXXXX")
cleanup() {
 status=$?
 if [ "$status" = 0 ]; then rm -rf "$tmp"; return; fi
 printf 'Weak override failed: scenario=%s strip=%s linker=%s fixups=legacy linked providers=%s load order=%s SDK=%s\n' \
  "${scenario:-setup}" "${mode:-setup}" "${control:-apple}" "${providers:-setup}" "${order:-link}" "$(xcrun --sdk macosx --show-sdk-version)" >&2
 /usr/bin/ld -v >&2
 printf 'Weak-override artefacts: %s\n' "$tmp" >&2
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
. "$root/tests/object/source_groups.sh"
source_macho_weak_overrides=$(object_test_source "$root/tests/object/macho_weak_overrides.meh" "$tmp/source-macho_weak_overrides")
cat > "$tmp/provider.s" <<'ASM'
.data
.p2align 3
.globl _weak_value, _provider_pointer
.weak_definition _weak_value
_weak_value: .quad 17
_provider_pointer: .quad _weak_value
.subsections_via_symbols
ASM
cat > "$tmp/strong.s" <<'ASM'
.data
.p2align 3
.globl _weak_value, _own_pointer
_weak_value: .quad 42
_own_pointer: .quad _weak_value
.subsections_via_symbols
ASM
sed '/^\.globl _weak_value/a\
.private_extern _weak_value' "$tmp/strong.s" > "$tmp/private.s"
sed '/^\.globl _weak_value/a\
.weak_definition _weak_value' "$tmp/strong.s" > "$tmp/weak.s"
cat > "$tmp/indirect.s" <<'ASM'
.data
.p2align 3
.globl _storage, _weak_value, _own_pointer
.private_extern _storage
_storage: .quad 42
_weak_value = _storage
_own_pointer: .quad _weak_value
.subsections_via_symbols
ASM
cat > "$tmp/common.s" <<'ASM'
.comm _weak_value,8,3
.data
.p2align 3
.globl _own_pointer
_own_pointer: .quad _weak_value
.subsections_via_symbols
ASM
cat > "$tmp/absolute.s" <<'ASM'
.globl _weak_value
_weak_value = 42
.data
.p2align 3
.globl _own_pointer
_own_pointer: .quad _weak_value
.subsections_via_symbols
ASM
cat "$tmp/absolute.s" > "$tmp/absolute-retained.s"
printf '.no_dead_strip _weak_value\n' >> "$tmp/absolute-retained.s"
cat > "$tmp/unused.s" <<'ASM'
.data
.p2align 3
.globl _weak_value, _anchor
.private_extern _weak_value
_weak_value: .quad 42
_anchor: .quad 1
.subsections_via_symbols
ASM
cat > "$tmp/absolute-user.s" <<'ASM'
.text
.p2align 2
.globl _start
_start:
 adrp x0, _weak_value@GOTPAGE
 ldr x0, [x0, _weak_value@GOTPAGEOFF]
 mov x16, #1
 svc #0x80
.subsections_via_symbols
ASM
sed '/^\.private_extern /d' "$tmp/unused.s" > "$tmp/unreferenced.s"
# LLVM's bind-table decoder derives segment indexes from sections. Keep a
# real text section so independent inspection also works after dead stripping.
cat > "$tmp/anchor.s" <<'ASM'
.text
.p2align 2
.globl _anchor_function, _start
_anchor_function: mov w0, #9
 ret
_start:
 mov x0, #0
 mov x16, #1
 svc #0x80
.subsections_via_symbols
ASM
cat > "$tmp/imported.s" <<'ASM'
.data
.p2align 3
.globl _imported_pointer
_imported_pointer: .quad _provider_pointer
.subsections_via_symbols
ASM
for source in provider strong private indirect common absolute absolute-retained absolute-user unused unreferenced weak anchor imported; do
	/usr/bin/clang -target arm64-apple-macos15 -c "$tmp/$source.s" -o "$tmp/$source.o"
done
/usr/bin/clang -target arm64-apple-macos15 -dynamiclib "$tmp/provider.o" -Wl,-no_fixup_chains -Wl,-install_name,"$tmp/provider.dylib" -o "$tmp/provider.dylib"
/usr/bin/clang -target arm64-apple-macos15 -dynamiclib "$tmp/strong.o" -Wl,-no_fixup_chains -Wl,-install_name,@rpath/other.dylib -o "$tmp/other.dylib"
/usr/bin/clang -target arm64-apple-macos15 -dynamiclib -Wl,-reexport_library,"$tmp/provider.dylib" -Wl,-rpath,@loader_path -Wl,-install_name,@rpath/umbrella.dylib -o "$tmp/umbrella.dylib"
scenarios='strong private indirect common absolute unused unreferenced executable executable-absolute executable-absolute-retained executable-absolute-referenced weak unlinked unreachable masking reexport reexport-used'
provider_context() {
	case "$scenario" in
		unlinked|unreachable) providers=none ;;
		masking) providers=other,provider ;;
		reexport|reexport-used) providers=umbrella ;;
		*) providers=provider ;;
	esac
}
for scenario in $scenarios; do
	provider_context
	source=$scenario
	case "$scenario" in unlinked|unreachable|masking|reexport|reexport-used) source=strong ;; esac
	if [ "$scenario" = executable ]; then source=unreferenced; fi
	case "$scenario" in executable-absolute|executable-absolute-referenced) source=absolute ;; executable-absolute-retained) source=absolute-retained ;; esac
	entry=anchor; if [ "$scenario" = executable-absolute-referenced ]; then entry=absolute-user; fi
	for mode in full live; do
		set -- "$tmp/provider.dylib"
		case "$scenario" in unlinked|unreachable) set -- ;; masking) set -- "$tmp/other.dylib" "$tmp/provider.dylib" ;; reexport) set -- "$tmp/umbrella.dylib" ;; reexport-used) set -- "$tmp/umbrella.dylib" "$tmp/imported.o" ;; esac
		if [ "$mode" = live ]; then set -- "$@" -Wl,-dead_strip; fi
		case "$scenario" in
			executable*) /usr/bin/clang -target arm64-apple-macos15 -nostdlib -Wl,-e,_start "$tmp/$source.o" "$tmp/$entry.o" "$@" -Wl,-no_fixup_chains -Wl,-rpath,@loader_path -o "$tmp/$scenario.$mode.apple.dylib" ;;
			*) /usr/bin/clang -target arm64-apple-macos15 -dynamiclib "$tmp/$source.o" "$tmp/$entry.o" "$@" -Wl,-no_fixup_chains -Wl,-rpath,@loader_path -o "$tmp/$scenario.$mode.apple.dylib" ;;
		esac
	done
done
cat > "$tmp/probe.c" <<'C'
#include <dlfcn.h>
#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
static void *load(const char *path) {
	void *image = dlopen(path, RTLD_NOW | RTLD_GLOBAL);
	if (!image) { fprintf(stderr, "%s\n", dlerror()); }
	return image;
}
int main(int argc, char **argv) {
	if (argc != 5) return 1;
	void *provider = NULL;
	if (strcmp(argv[3], "before") == 0 && !(provider = load(argv[2]))) return 2;
	void *image = load(argv[1]);
	if (!image) return 3;
	int (*anchor)(void) = dlsym(image, "anchor_function");
	if (!anchor || anchor() != 9) return 6;
	if (!provider && !(provider = load(argv[2]))) return 4;
	uintptr_t **bound = dlsym(provider, "provider_pointer");
	uintptr_t **own = dlsym(image, "own_pointer");
	if (!bound || !*bound) return 5;
	int absolute = strcmp(argv[4], "absolute") == 0;
	uintptr_t bound_value = absolute && (uintptr_t)*bound == 42 ? 42 : **bound;
	uintptr_t own_value = !own ? 0 : absolute ? (uintptr_t)*own : **own;
	printf("%" PRIuPTR " %" PRIuPTR "\n", bound_value, own_value);
	return 0;
}
C
/usr/bin/clang -Wall -Wextra -Werror "$tmp/probe.c" -o "$tmp/probe"
inspect_control() {
	control=$1
	provider_context
	order=link
	image="$tmp/$scenario.$mode.$control.dylib"
	record="$tmp/$scenario.$mode.$control"
	xcrun dyld_info -validate_only "$image" > "$tmp/validation" 2>&1 || { cat "$tmp/validation" >&2; exit 1; }
	"$objdump" --macho --weak-bind "$image" > "$tmp/table"
	awk '$1 == "strong" { print $2 }' "$tmp/table" > "$record.strong"
	xcrun dyld_info -exports "$image" > "$tmp/exports"
	awk '$2 == "_weak_value" { print $2 }' "$tmp/exports" > "$record.exports"
	ruby -e 'puts(File.binread(ARGV.fetch(0)).unpack1("@24V") & 0x18000)' "$image" > "$record.flags"
	/usr/bin/codesign -s - -f "$image"
	case "$scenario" in executable*) chmod +x "$image" ;; esac
	for order in before after; do
		case "$scenario" in
			executable*)
				result=0; "$image" > "$record.$order" || result=$?
				expected_exit=0; if [ "$scenario" = executable-absolute-referenced ]; then expected_exit=42; fi
				[ "$result" = "$expected_exit" ] || { echo "$scenario $mode $control exited $result" >&2; exit 1; }
				;;
			*) "$tmp/probe" "$image" "$tmp/provider.dylib" "$order" "$scenario" > "$record.$order" ;;
		esac
	done
	order=metadata
	expected=_weak_value
	case "$scenario:$mode" in weak:*|unlinked:*|unreachable:*|unused:live|executable:live|executable-absolute:live|reexport:*) expected= ;; esac
	if [ "$scenario" = masking ]; then
		# Apple ld 27106.1 can omit the marker with the same ordered inputs.
		# Both outputs must keep the overriding image's own reference strong.
		if [ "$control" = apple ] && [ ! -s "$record.strong" ]; then
			expected=
			printf 'Apple legacy weak marker absent for masking (%s)\n' "$mode"
		fi
		printf '%s\n' _weak_value | diff -u - "$record.exports"
		printf '%s\n' '17 42' | diff -u - "$record.before"
		if [ -n "$expected" ]; then
			printf '%s\n' 32768 | diff -u - "$record.flags"
			printf '%s\n' '42 42' | diff -u - "$record.after"
		else
			printf '%s\n' 0 | diff -u - "$record.flags"
			printf '%s\n' '17 42' | diff -u - "$record.after"
		fi
	fi
	if [ -n "$expected" ]; then printf '%s\n' "$expected" > "$tmp/expected"; else : > "$tmp/expected"; fi
	diff -u "$tmp/expected" "$record.strong"
	printf 'weak override: %s %s %s passed\n' "$scenario" "$mode" "$control"
}
for scenario in $scenarios; do
	for mode in full live; do inspect_control apple; done
done
export MEH_CACHE_DIR="$tmp/cache" MEH_WEAK_OVERRIDE_DIR="$tmp"
"$compiler" build "$source_macho_weak_overrides" --stdlib "$root/stdlib" --static-runtime --static-stdlib --strip never --force -o "$tmp/generator"
"$tmp/generator"
for scenario in $scenarios; do
	for mode in full live; do
		for implementation in meh command; do
			inspect_control "$implementation"
			for part in strong flags exports before after; do
				if [ "$scenario" = masking ] && [ ! -s "$tmp/$scenario.$mode.apple.strong" ]; then continue; fi
				order=$part
				diff -u "$tmp/$scenario.$mode.apple.$part" "$record.$part"
			done
		done
	done
done
