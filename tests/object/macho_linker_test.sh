#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: macho_linker_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-macho-linker.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Mach-O linker artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
. "$root/tests/object/source_groups.sh"
source_macho_linker=$(object_test_source "$root/tests/object/macho_linker.meh" "$tmp/source-macho_linker")
cat > "$tmp/executable.s" <<'EOF'
.section __TEXT,__text,regular,pure_instructions
.p2align 2
.globl _start
_start:
 bl _getpid
 b _fixture_exit
EOF
cat > "$tmp/executable-helper.s" <<'EOF'
.section __TEXT,__text,regular,pure_instructions
.p2align 2
.globl _fixture_exit
_fixture_exit:
 mov x0, #23
 mov x16, #1
 svc #0x80
EOF
cat > "$tmp/dylib.s" <<'EOF'
.section __TEXT,__text,regular,pure_instructions
.p2align 2
.globl _answer, _caller, _address, _internal_address, _dependency_answer, _host_answer, _weak_parent, _weak_uid
_answer: b _helper
_caller:
 stp x29, x30, [sp, #-16]!
 mov x29, sp
 bl _getpid
 ldp x29, x30, [sp], #16
 ret
_address:
 adrp x0, _getpid@GOTPAGE
 ldr x0, [x0, _getpid@GOTPAGEOFF]
 ret
_internal_address:
 adrp x0, _helper@GOTPAGE
 ldr x0, [x0, _helper@GOTPAGEOFF]
 ret
_dependency_answer: b _dependency_value
_host_answer: b _meh_link_test_host_value
_weak_parent: b _getppid
_weak_uid: b _getuid
.section __DATA,__data
.p2align 3
.globl _pointer, _imported, _minus, _weak_ptr, _weak_uid_ptr, _host_ptr, _optional_ptr
.weak_reference _getppid
.weak_reference _getuid
.weak_reference _meh_link_test_missing_optional
_pointer: .quad _helper
_imported: .quad _getpid+4
_minus: .quad _getpid-4
_weak_ptr: .quad _getppid
_weak_uid_ptr: .quad _getuid
_host_ptr: .quad _meh_link_test_host_value
_optional_ptr: .quad _meh_link_test_missing_optional
.comm _common,16,4
EOF
cat > "$tmp/dylib-helper.s" <<'EOF'
.section __TEXT,__text,regular,pure_instructions
.p2align 2
.globl _helper, _strong_parent
_helper:
 mov w0, #42
 ret
_strong_parent: b _getppid
EOF
cat > "$tmp/weak.s" <<'EOF'
.section __TEXT,__text,regular,pure_instructions
.globl _weak_helper
.weak_definition _weak_helper
_weak_helper: ret
.subsections_via_symbols
EOF
for name in executable executable-helper dylib dylib-helper weak; do /usr/bin/clang -target arm64-apple-macos11 -c "$tmp/$name.s" -o "$tmp/$name.o"; done
printf 'int dependency_value(void) { return 67; }\n' > "$tmp/dependency.c"
/usr/bin/clang -target arm64-apple-macos11 -dynamiclib -Wl,-install_name,@rpath/libdependency.dylib "$tmp/dependency.c" -o "$tmp/libdependency.dylib"
/usr/bin/clang -target arm64-apple-macos11 -dynamiclib -Wl,-undefined,dynamic_lookup "$tmp/dylib.o" -o "$tmp/apple-dynamic-lookup.dylib"
xcrun dyld_info -fixups "$tmp/apple-dynamic-lookup.dylib" > "$tmp/apple-dynamic-lookup.fixups"
grep -q '<flat-namespace>/_meh_link_test_host_value' "$tmp/apple-dynamic-lookup.fixups"
grep -q '<flat-namespace>/_meh_link_test_missing_optional \[weak-import\]' "$tmp/apple-dynamic-lookup.fixups"
/usr/bin/clang -target arm64-apple-macos11 -dynamiclib -Wl,-undefined,dynamic_lookup "$tmp/dylib.o" "$tmp/dylib-helper.o" -o "$tmp/apple-weak-mismatch.dylib"
xcrun dyld_info -fixups "$tmp/apple-weak-mismatch.dylib" > "$tmp/apple-weak-mismatch.fixups"
grep '_getppid' "$tmp/apple-weak-mismatch.fixups" > "$tmp/apple-strong.rows"
if grep -q '\[weak-import\]' "$tmp/apple-strong.rows"; then echo 'Apple ld unexpectedly kept a mixed import weak' >&2; exit 1; fi
grep '_getuid.*\[weak-import\]' "$tmp/apple-weak-mismatch.fixups" > /dev/null
/usr/bin/ar rcs "$tmp/executable.a" "$tmp/executable-helper.o"
/usr/bin/ar rcs "$tmp/dylib.a" "$tmp/dylib-helper.o"
cat > "$tmp/probe.c" <<'EOF'
#include <dlfcn.h>
#include <stdint.h>
#include <stdio.h>
#include <unistd.h>
int meh_link_test_host_value(void) { return 91; }
int main(int argc, char **argv) {
  if (argc != 2) return 1;
  void *handle = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
  if (!handle) { fprintf(stderr, "%s\n", dlerror()); return 2; }
  int (*answer)(void) = (int (*)(void))dlsym(handle, "answer");
  int (*helper)(void) = (int (*)(void))dlsym(handle, "helper");
  int (*caller)(void) = (int (*)(void))dlsym(handle, "caller");
  void *(*address)(void) = (void *(*)(void))dlsym(handle, "address");
  void *(*internal_address)(void) = (void *(*)(void))dlsym(handle, "internal_address");
  int (*dependency_answer)(void) = (int (*)(void))dlsym(handle, "dependency_answer");
  int (*host_answer)(void) = (int (*)(void))dlsym(handle, "host_answer");
  int (*weak_parent)(void) = (int (*)(void))dlsym(handle, "weak_parent");
  unsigned (*weak_uid)(void) = (unsigned (*)(void))dlsym(handle, "weak_uid");
  void **pointer = (void **)dlsym(handle, "pointer");
  uintptr_t *imported = (uintptr_t *)dlsym(handle, "imported");
  uintptr_t *minus = (uintptr_t *)dlsym(handle, "minus");
  void **weak_ptr = (void **)dlsym(handle, "weak_ptr");
  void **weak_uid_ptr = (void **)dlsym(handle, "weak_uid_ptr");
  void **host_ptr = (void **)dlsym(handle, "host_ptr");
  void **optional_ptr = (void **)dlsym(handle, "optional_ptr");
  void *getpid_symbol = dlsym(RTLD_DEFAULT, "getpid");
  void *getppid_symbol = dlsym(RTLD_DEFAULT, "getppid");
  void *getuid_symbol = dlsym(RTLD_DEFAULT, "getuid");
  uint64_t *common = (uint64_t *)dlsym(handle, "common");
  if (!answer || !helper || !caller || !address || !internal_address || !dependency_answer || !host_answer || !weak_parent || !weak_uid || !pointer || !imported || !minus || !weak_ptr || !weak_uid_ptr || !host_ptr || !optional_ptr || !common ||
      !getpid_symbol || !getppid_symbol || !getuid_symbol || answer() != 42 || caller() != getpid() || weak_parent() != getppid() || weak_uid() != getuid() || *weak_uid_ptr != getuid_symbol ||
      address() != getpid_symbol || internal_address() != (void *)helper || dependency_answer() != 67 || host_answer() != 91 || *host_ptr != (void *)meh_link_test_host_value || *optional_ptr != NULL || *imported != (uintptr_t)getpid_symbol + 4 ||
      *minus != (uintptr_t)getpid_symbol - 4 || *weak_ptr != getppid_symbol ||
      *pointer != (void *)helper || common[0] != 0 || common[1] != 0 ||
      ((uintptr_t)common & 15) != 0) return 3;
  return dlclose(handle) != 0;
}
EOF
/usr/bin/clang -Wl,-export_dynamic "$tmp/probe.c" -o "$tmp/probe"
cat > "$tmp/probe-missing.c" <<'EOF'
#include <dlfcn.h>
#include <stdio.h>
#include <string.h>
int main(int argc, char **argv) {
  if (argc != 2) return 1;
  void *handle = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
  if (handle) { dlclose(handle); return 2; }
  const char *message = dlerror();
  if (!message || !strstr(message, "meh_link_test_host_value")) {
    fprintf(stderr, "%s\n", message ? message : "missing loader diagnostic"); return 3;
  }
  return 0;
}
EOF
/usr/bin/clang "$tmp/probe-missing.c" -o "$tmp/probe-missing"
export MEH_CACHE_DIR="$tmp/cache" MEH_MACHO_LINKER_DIR="$tmp" MEH_MACHO_LINKER_SDK="$(xcrun --sdk macosx --show-sdk-path)"
if /usr/bin/arch -x86_64 /usr/bin/true 2>/dev/null; then
	export MEH_MACHO_LINKER_INTEL=1
	/usr/bin/clang -target x86_64-apple-macos15 -c "$root/tests/object/amd64/live_addends.s" -o "$tmp/live-addends.o"
	mld=${MEH_TEST_MLD:-$tmp/mld}
	if [ -z "${MEH_TEST_MLD:-}" ]; then
		MEH_BACKEND= "$compiler" build "$root/tools/mld/main.meh" --stdlib "$root/stdlib" --static-runtime --static-stdlib -o "$mld"
	fi
	for mode in full live; do
		set --
		if [ "$mode" = live ]; then set -- -dead_strip; fi
		for linker in /usr/bin/ld "$mld"; do
			"$linker" -arch x86_64 -platform_version macos 15.0 15.0 -syslibroot "$MEH_MACHO_LINKER_SDK" "$@" "$tmp/live-addends.o" -lSystem -o "$tmp/${linker##*/}-addends-$mode"
		done
	done
fi
for backend in '' llvm; do
	MEH_BACKEND="$backend" "$compiler" build "$source_macho_linker" --stdlib "$root/stdlib" --static-runtime --static-stdlib --strip never --force -o "$tmp/linker-test"
	"$tmp/linker-test"
	if [ "${MEH_MACHO_LINKER_INTEL:-}" = 1 ]; then
		for linker in ld "${mld##*/}" api; do
			for mode in full live; do
				programme="$tmp/$linker-addends-$mode"
				/usr/bin/codesign -s - -f "$programme"
				chmod +x "$programme"
				/usr/bin/arch -x86_64 "$programme"
				/usr/bin/nm "$programme" > "$tmp/addends.symbols"
				for symbol in _dead_code _dead_data; do
					if [ "$mode" = full ]; then
						grep -q " $symbol\$" "$tmp/addends.symbols"
					elif grep -q " $symbol\$" "$tmp/addends.symbols"; then
						printf '%s retained %s\n' "$linker" "$symbol" >&2
						exit 1
					fi
				done
			done
		done
	fi
	xcrun dyld_info -exports "$tmp/dylib-weak.linked" | grep '_weak_helper.*\[weak-def\]' > /dev/null
	for name in dylib dylib-reversed dylib-weak; do
		xcrun dyld_info -fixups "$tmp/$name.linked" > "$tmp/meh-dynamic-lookup.fixups"
		grep -q '<flat-namespace>/_meh_link_test_host_value' "$tmp/meh-dynamic-lookup.fixups"
		grep -q '<flat-namespace>/_meh_link_test_missing_optional \[weak-import\]' "$tmp/meh-dynamic-lookup.fixups"
		grep '_getppid' "$tmp/meh-dynamic-lookup.fixups" > "$tmp/meh-strong.rows"
		[ "$(wc -l < "$tmp/meh-strong.rows")" -ge 2 ] || { echo 'mixed import bind sites missing' >&2; exit 1; }
		if grep -q '\[weak-import\]' "$tmp/meh-strong.rows"; then echo 'mixed import retained weak binding' >&2; exit 1; fi
		grep '_getuid' "$tmp/meh-dynamic-lookup.fixups" > "$tmp/meh-weak.rows"
		[ "$(wc -l < "$tmp/meh-weak.rows")" -ge 2 ] || { echo 'weak-only import bind sites missing' >&2; exit 1; }
		if grep -v '\[weak-import\]' "$tmp/meh-weak.rows"; then echo 'weak-only import lost weak binding' >&2; exit 1; fi
	done
	for name in executable dylib dylib-reversed dylib-weak; do
		if ! xcrun dyld_info -validate_only "$tmp/$name.linked" > "$tmp/$name.validation" 2>&1 || [ "$(wc -l < "$tmp/$name.validation")" -ne 1 ]; then cat "$tmp/$name.validation" >&2; exit 1; fi
		/usr/bin/codesign -s - -f "$tmp/$name.linked"
	done
	chmod +x "$tmp/executable.linked"
	status=0; "$tmp/executable.linked" || status=$?
	[ "$status" = 23 ] || { echo "linked executable returned $status" >&2; exit 1; }
	"$tmp/probe" "$tmp/dylib.linked" || { echo 'linked dylib failed runtime checks' >&2; exit 1; }
	"$tmp/probe" "$tmp/dylib-reversed.linked" || { echo 'reversed dylib failed runtime checks' >&2; exit 1; }
	"$tmp/probe" "$tmp/dylib-weak.linked" || { echo 'weak-export dylib failed runtime checks' >&2; exit 1; }
	"$tmp/probe-missing" "$tmp/dylib.linked" || { echo 'missing strong dynamic symbol was not rejected' >&2; exit 1; }
done
