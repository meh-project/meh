#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: mld_darwin_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
mkdir -p "${TMPDIR:-$root/.bench-work}"
tmp=$(mktemp -d "${TMPDIR:-$root/.bench-work}/meh-mld-darwin.XXXXXX")
sdk=$(xcrun --sdk macosx --show-sdk-path)
cleanup() { status=$?; if [ "$status" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$tmp"; else printf 'mld Darwin artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
executable() {
	[ -x "$1" ] || { printf 'mld output lacks execute permission: %s\n' "$1" >&2; exit 1; }
}
validate() {
	if ! xcrun dyld_info -validate_only "$1" > "$tmp/validation" 2>&1 || [ "$(wc -l < "$tmp/validation")" -ne 1 ]; then
		cat "$tmp/validation" >&2; exit 1
	fi
}
# Every successful mld image must also be consumable by the public inspector.
# Keep the original Apple loader/symbol/runtime controls below independent.
link_macho() {
	"$tmp/mld" "$@" || return $?
	output=
	pending=false
	for arg do
		if "$pending"; then output=$arg; pending=false
		elif [ "$arg" = -o ]; then pending=true
		fi
	done
	[ -n "$output" ] || return 0
	MEH_LEAK=1 "$tmp/mob" "$output" > "$tmp/inspection" 2> "$tmp/inspection-errors" || {
		cat "$tmp/inspection-errors" >&2; return 1
	}
	grep -q '^meh leak report: 0 object(s) never freed' "$tmp/inspection-errors" || {
		cat "$tmp/inspection-errors" >&2; return 1
	}
}
cat > "$tmp/main.s" <<'EOF'
.section __TEXT,__text,regular,pure_instructions
.globl _start
_start: b _finish
EOF
cat > "$tmp/helper.s" <<'EOF'
.section __TEXT,__text,regular,pure_instructions
.globl _finish
_finish:
 mov x0, #37
 mov x16, #1
 svc #0x80
EOF
cat > "$tmp/dylib.s" <<'EOF'
.section __TEXT,__text,regular,pure_instructions
.globl _answer
.private_extern _private_answer
_answer:
_private_answer:
local_answer: mov w0, #42
 ret
EOF
cat > "$tmp/dead.s" <<'EOF'
.section __TEXT,__text,regular,pure_instructions
.globl _start, _dead
_start: b _finish
_dead: b _missing_dead_symbol
.subsections_via_symbols
EOF
cat > "$tmp/dead-dylib.s" <<'EOF'
.section __TEXT,__text,regular,pure_instructions
.globl _live_call, _private_dead
.private_extern _private_dead
_live_call: b _getpid
_private_dead: b _missing_dead_symbol
.subsections_via_symbols
EOF
cat > "$tmp/initialisers.s" <<'EOF'
.section __TEXT,__text,regular,pure_instructions
.globl _exposed
_exposed: ret
initialise: b _meh_test_initialise
terminate: b _meh_test_terminate
.section __DATA,__mod_init_func,mod_init_funcs
.quad initialise
.section __DATA,__mod_term_func,mod_term_funcs
.quad terminate
.subsections_via_symbols
EOF
cat > "$tmp/archive-main.s" <<'EOF'
.section __TEXT,__text,regular,pure_instructions
.globl _start, _dead_archive_reference
_start:
 adrp x8, _archive_counter@PAGE
 ldr x8, [x8, _archive_counter@PAGEOFF]
 cmp x8, #1
 b.ne Lbad
 mov x0, #37
 b Lexit
Lbad: mov x0, #42
Lexit: mov x16, #1
 svc #0x80
_dead_archive_reference: b _archive_target
.section __DATA,__data
.p2align 3
.globl _archive_counter
_archive_counter: .quad 0
.subsections_via_symbols
EOF
cat > "$tmp/archive-member.s" <<'EOF'
.section __TEXT,__text,regular,pure_instructions
.globl _archive_target
_archive_target: ret
archive_initialise:
 adrp x8, _archive_counter@PAGE
 add x8, x8, _archive_counter@PAGEOFF
 mov x9, #1
 str x9, [x8]
 ret
.section __DATA,__mod_init_func,mod_init_funcs
.quad archive_initialise
.subsections_via_symbols
EOF
cat > "$tmp/weak-absolute.s" <<'EOF'
.globl _weak_absolute
.weak_definition _weak_absolute
_weak_absolute = 42
EOF
cat > "$tmp/debug.s" <<'EOF'
.section __DWARF,__debug_info,regular,debug
.byte 0
EOF
cat > "$tmp/whole-object.s" <<'EOF'
.section __TEXT,__text,regular,pure_instructions
.globl _start, _whole_dead
_start:
 mov x0, #37
 mov x16, #1
 svc #0x80
_whole_dead: ret
.section __DATA,__data
.globl _whole_data
_whole_data: .quad 73
EOF
cat > "$tmp/objc-metadata.s" <<'EOF'
.section __DATA,__objc_classlist,regular
.quad _registered_class
.section __DATA,__data
.globl _registered_class
_registered_class: .quad 73
.section __DATA,__objc_imageinfo,regular,no_dead_strip
.long 0, 64
.subsections_via_symbols
EOF
cat > "$tmp/objc-imageinfo.s" <<'EOF'
.section __DATA,__objc_imageinfo,regular,no_dead_strip
.long 0, 64
.subsections_via_symbols
EOF
cat > "$tmp/weak-live.s" <<'EOF'
.section __DATA,__data
.globl _weak_pointer
.weak_reference _meh_dead_strip_missing
_weak_pointer: .quad _meh_dead_strip_missing
.subsections_via_symbols
EOF
cat > "$tmp/strong-dead.s" <<'EOF'
.section __DATA,__data
.globl _strong_dead_pointer
.private_extern _strong_dead_pointer
_strong_dead_pointer: .quad _meh_dead_strip_missing
.subsections_via_symbols
EOF
cat > "$tmp/client.s" <<'EOF'
.section __TEXT,__text,regular,pure_instructions
.globl _client_answer, _client_pid
_client_answer: b _answer
_client_pid: b _getpid
EOF
cat > "$tmp/choice.s" <<'EOF'
.section __TEXT,__text,regular,pure_instructions
.globl _choice
_choice: mov w0, #19
 ret
EOF
cat > "$tmp/choice-client.s" <<'EOF'
.section __TEXT,__text,regular,pure_instructions
.globl _client_answer
_client_answer: b _choice
.globl _client_pid
_client_pid: b _getpid
EOF
cat > "$tmp/framework.s" <<'EOF'
.section __TEXT,__text,regular,pure_instructions
.globl _framework_time, _framework_pid
_framework_time: b _CFAbsoluteTimeGetCurrent
_framework_pid: b _getpid
EOF
cat > "$tmp/reexport.s" <<'EOF'
.section __TEXT,__text,regular,pure_instructions
.globl _reexport_client
_reexport_client: b _sdk_child
EOF
for name in main helper dylib client choice choice-client framework reexport dead dead-dylib initialisers archive-main archive-member weak-absolute debug whole-object objc-metadata objc-imageinfo weak-live strong-dead; do /usr/bin/clang -target arm64-apple-macos11 -c "$tmp/$name.s" -o "$tmp/$name.o"; done
/usr/bin/ar rcs "$tmp/helper.a" "$tmp/helper.o"
/usr/bin/ar rcs "$tmp/archive.a" "$tmp/archive-member.o"
printf '.text\n.globl _finish\n_finish: ret\n' > "$tmp/x86-helper.s"
/usr/bin/clang -target x86_64-apple-macos11 -c "$tmp/x86-helper.s" -o "$tmp/x86-helper.o"
/usr/bin/ar rcs "$tmp/x86-helper.a" "$tmp/x86-helper.o"
/usr/bin/lipo -create "$tmp/helper.a" "$tmp/x86-helper.a" -output "$tmp/universal-helper.a"
/usr/bin/lipo -create "$tmp/helper.o" "$tmp/x86-helper.o" -output "$tmp/universal-helper.o"
export MEH_CACHE_DIR="$tmp/cache"
"$compiler" build "$root/tools/mld/main.meh" --stdlib "$root/stdlib" --static-runtime --static-stdlib --linker mld --strip never --force -o "$tmp/mld"
"$compiler" build "$root/tools/mob/main.meh" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib --linker mld --force -o "$tmp/mob"
# The linker accepts regular objects larger than the generic file-read limit.
cat > "$tmp/large.s" <<'EOF'
.section __DATA,__data
.globl _large_unused
_large_unused:
.space 67108865
.subsections_via_symbols
EOF
/usr/bin/clang -target arm64-apple-macos11 -c "$tmp/large.s" -o "$tmp/large.o"
[ "$(stat -f %z "$tmp/large.o")" -gt 67108864 ]
link_macho -arch arm64 -platform_version macos 11 11 -dead_strip -e _start -o "$tmp/large-output" "$tmp/main.o" "$tmp/helper.o" "$tmp/large.o"
validate "$tmp/large-output"
rm "$tmp/large.o"
truncate -s 268435457 "$tmp/oversized.o"
if "$tmp/mld" -arch arm64 -platform_version macos 11 11 -e _start -o "$tmp/too-large" "$tmp/main.o" "$tmp/oversized.o" > "$tmp/error" 2>&1; then
	echo 'accepted object exceeding the Mach-O input limit' >&2; exit 1
fi
grep -Fq 'file snapshot exceeds 268435456 bytes' "$tmp/error"
[ ! -e "$tmp/too-large" ]
rm "$tmp/oversized.o"
# Raw unwind sections must still be checked when finalising a newly written image.
cat > "$tmp/bad-unwind.s" <<'EOF'
.section __TEXT,__unwind_info
.long 99
.space 24
EOF
/usr/bin/clang -target arm64-apple-macos11 -c "$tmp/bad-unwind.s" -o "$tmp/bad-unwind.o"
if "$tmp/mld" -arch arm64 -platform_version macos 15 15 -dylib -o "$tmp/bad-unwind.dylib" "$tmp/dylib.o" "$tmp/bad-unwind.o" > "$tmp/error" 2>&1; then
	echo 'accepted unsupported compact unwind version' >&2; exit 1
fi
grep -Fxq 'mld: object: unsupported compact unwind version' "$tmp/error"
for policy in default all external; do
	set --
	case $policy in all) set -- --keep-local-symbols ;; external) set -- -x ;; esac
	link_macho -arch arm64 -platform_version macos 15 15 -dylib "$@" -o "$tmp/symbols-$policy.dylib" "$tmp/dylib.o"
	/usr/bin/nm -ap "$tmp/symbols-$policy.dylib" > "$tmp/symbols"
	grep -Eq '[[:space:]]_answer$' "$tmp/symbols"
	if [ "$policy" = all ]; then
		grep -Eq '[[:space:]]local_answer$' "$tmp/symbols"
		grep -Eq '[[:space:]]_private_answer$' "$tmp/symbols"
	else
		if grep -Eq '[[:space:]](local_answer|_private_answer)$' "$tmp/symbols"; then echo '-x retained a non-global symbol' >&2; exit 1; fi
		/usr/bin/ld -arch arm64 -platform_version macos 15 15 -syslibroot "$sdk" -lSystem -dylib -x -o "$tmp/apple-symbols.dylib" "$tmp/dylib.o"
		/usr/bin/nm -ap "$tmp/apple-symbols.dylib" > "$tmp/apple-symbols"
		grep -Eq '[[:space:]]_answer$' "$tmp/apple-symbols"
		if grep -Eq '[[:space:]](local_answer|_private_answer)$' "$tmp/apple-symbols"; then echo 'Apple -x retained a non-global symbol' >&2; exit 1; fi
	fi
done
cat > "$tmp/hints.s" <<'EOF'
.text
.globl _address
_address:
Lpage: adrp x0, _value@PAGE
Loff: add x0, x0, _value@PAGEOFF
 ret
.loh AdrpAdd Lpage, Loff
.data
.p2align 2
_value: .long 7
EOF
/usr/bin/clang -target arm64-apple-macos11 -c "$tmp/hints.s" -o "$tmp/hints.o"
otool -l "$tmp/hints.o" | grep -q LC_LINKER_OPTIMIZATION_HINT
link_macho -arch arm64 -platform_version macos 11 11 -dylib -o "$tmp/hints.dylib" "$tmp/hints.o"
/usr/bin/codesign -s - -f "$tmp/hints.dylib"
cat > "$tmp/hints-probe.c" <<'EOF'
#include <dlfcn.h>
int main(int argc, char **argv) {
 if (argc != 2) return 1;
 void *h = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
 if (!h) return 2;
 int *(*address)(void) = (int *(*)(void))dlsym(h, "address");
 return !address || *address() != 7 || dlclose(h) != 0;
}
EOF
/usr/bin/clang "$tmp/hints-probe.c" -o "$tmp/hints-probe"
"$tmp/hints-probe" "$tmp/hints.dylib"
# The same instruction can bind directly to another object or require a
# dynamic slot check. Preserve the ADDEND's original position in that check.
printf '.text\n.globl _late\n_late: nop\n ret\n' > "$tmp/late.s"
/usr/bin/clang -target arm64-apple-macos11 -c "$tmp/late.s" -o "$tmp/late.o"
for form in branch page; do
	case "$form" in
		branch) instruction='b _late+4'; diagnostic='dynamic branch addends are unsupported' ;;
		page) instruction='adrp x0, _late@PAGE'; diagnostic='direct page relocation to a dynamic symbol is unsupported' ;;
	esac
	printf '.text\n.globl _entry\n_entry: %s\n ret\n.subsections_via_symbols\n' "$instruction" > "$tmp/direct.s"
	/usr/bin/clang -target arm64-apple-macos11 -c "$tmp/direct.s" -o "$tmp/direct.o"
	link_macho -arch arm64 -platform_version macos 15 15 -dylib -dead_strip -o "$tmp/direct.dylib" "$tmp/direct.o" "$tmp/late.o"
	if link_macho -arch arm64 -platform_version macos 15 15 -dylib -dead_strip -undefined dynamic_lookup -o "$tmp/import.dylib" "$tmp/direct.o" > "$tmp/error" 2>&1; then
		echo "accepted an unsupported dynamic $form relocation" >&2; exit 1
	fi
	grep -Fq "$diagnostic" "$tmp/error"
done
link_macho -dynamic -arch arm64 -platform_version macos 11.0 11.0 -e _start -rpath '@loader_path/lib space' -rpath @loader_path -rpath '@loader_path/lib space' -o "$tmp/output" "$tmp/main.o" "$tmp/helper.a"
executable "$tmp/output"
cp "$tmp/output" "$tmp/first-output"
chmod 600 "$tmp/output"
link_macho -dynamic -arch arm64 -platform_version macos 11.0 11.0 -e _start -rpath '@loader_path/lib space' -rpath @loader_path -rpath '@loader_path/lib space' -o "$tmp/output" "$tmp/main.o" "$tmp/helper.a"
executable "$tmp/output"
cmp "$tmp/first-output" "$tmp/output"
/usr/bin/ld -dynamic -arch arm64 -platform_version macos 11.0 11.0 -syslibroot "$sdk" -e _start -rpath '@loader_path/lib space' -rpath @loader_path -rpath '@loader_path/lib space' -o "$tmp/apple-rpaths" "$tmp/main.o" "$tmp/helper.a" -lSystem
ruby - "$tmp/output" "$tmp/apple-rpaths" <<'RUBY'
ARGV.each do |path|
  bytes = File.binread(path)
  at = 32
  paths = []
  bytes.unpack1('@16V').times do
    command, size = bytes.byteslice(at, 8).unpack('V2')
    if command == 0x8000001c
      offset = bytes.unpack1("@#{at + 8}V")
      paths << bytes.byteslice(at + offset, size - offset).split("\0", 2).first
    end
    at += size
  end
  raise "duplicate or reordered rpaths in #{path}: #{paths.inspect}" unless paths == ['@loader_path/lib space', '@loader_path']
end
RUBY
validate "$tmp/output"
/usr/bin/codesign -s - -f "$tmp/output"
status=0; "$tmp/output" || status=$?
[ "$status" = 37 ] || { echo "mld executable returned $status" >&2; exit 1; }
link_macho -dynamic -arch arm64 -platform_version macos 11.0 11.0 -dylib -install_name @rpath/libtest.dylib -rpath @loader_path -o "$tmp/libtest.dylib" "$tmp/dylib.o" -force_load "$tmp/helper.a"
executable "$tmp/libtest.dylib"
validate "$tmp/libtest.dylib"
/usr/bin/codesign -s - -f "$tmp/libtest.dylib"
cat > "$tmp/probe.c" <<'EOF'
#include <dlfcn.h>
int main(int argc, char **argv) {
  if (argc != 2) return 1;
  void *handle = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
  if (!handle) return 2;
  int (*answer)(void) = (int (*)(void))dlsym(handle, "answer");
  void *forced = dlsym(handle, "finish");
  return !answer || answer() != 42 || !forced || dlclose(handle) != 0;
}
EOF
/usr/bin/clang "$tmp/probe.c" -o "$tmp/probe"
"$tmp/probe" "$tmp/libtest.dylib"
link_macho -arch arm64 -platform_version macos 11.0 11.0 -syslibroot "$sdk" -dead_strip -e _start -o "$tmp/dead-executable" "$tmp/dead.o" "$tmp/helper.o" -lSystem
validate "$tmp/dead-executable"
xcrun dyld_info -exports "$tmp/dead-executable" > "$tmp/dead.exports"
grep -q '_start' "$tmp/dead.exports"
if grep -q '_dead' "$tmp/dead.exports"; then echo 'discarded executable symbol was exported' >&2; exit 1; fi
/usr/bin/codesign -s - -f "$tmp/dead-executable"
executable "$tmp/dead-executable"
status=0; "$tmp/dead-executable" || status=$?
[ "$status" = 37 ] || { echo "dead-stripped executable returned $status" >&2; exit 1; }
for universal in "$tmp/universal-helper.a" "$tmp/universal-helper.o"; do
	link_macho -arch arm64 -platform_version macos 11.0 11.0 -syslibroot "$sdk" -dead_strip -e _start -o "$tmp/universal-executable" "$tmp/dead.o" "$universal" -lSystem
	validate "$tmp/universal-executable"
	/usr/bin/codesign -s - -f "$tmp/universal-executable"
	executable "$tmp/universal-executable"
	status=0; "$tmp/universal-executable" || status=$?
	[ "$status" = 37 ] || { echo "universal input executable returned $status" >&2; exit 1; }
done
link_macho -arch arm64 -platform_version macos 11.0 11.0 -syslibroot "$sdk" -dead_strip -e _start -o "$tmp/whole-executable" "$tmp/whole-object.o" -lSystem
validate "$tmp/whole-executable"
xcrun dyld_info -exports "$tmp/whole-executable" > "$tmp/whole.exports"
grep -q '_whole_dead' "$tmp/whole.exports"
grep -q '_whole_data' "$tmp/whole.exports"
link_macho -arch arm64 -platform_version macos 11.0 11.0 -syslibroot "$sdk" -dead_strip -e _start -o "$tmp/archive-executable" "$tmp/archive-main.o" "$tmp/archive.a" -lSystem
validate "$tmp/archive-executable"
xcrun dyld_info -exports "$tmp/archive-executable" > "$tmp/archive.exports"
if grep -q '_archive_target' "$tmp/archive.exports"; then echo 'dead archive target was exported' >&2; exit 1; fi
/usr/bin/codesign -s - -f "$tmp/archive-executable"
executable "$tmp/archive-executable"
status=0; "$tmp/archive-executable" || status=$?
[ "$status" = 37 ] || { echo "archive initializer executable returned $status" >&2; exit 1; }
/usr/bin/ld -arch arm64 -platform_version macos 11.0 11.0 -syslibroot "$sdk" -dead_strip -e _start -o "$tmp/apple-archive-executable" "$tmp/archive-main.o" "$tmp/archive.a" -lSystem
status=0; "$tmp/apple-archive-executable" || status=$?
[ "$status" = 37 ] || { echo "Apple archive initializer executable returned $status" >&2; exit 1; }
link_macho -arch arm64 -platform_version macos 11.0 11.0 -syslibroot "$sdk" -dylib -dead_strip -o "$tmp/dead-dylib.dylib" "$tmp/dead-dylib.o" -lSystem
validate "$tmp/dead-dylib.dylib"
xcrun dyld_info -fixups "$tmp/dead-dylib.dylib" > "$tmp/dead-dylib.fixups"
grep -q '_getpid' "$tmp/dead-dylib.fixups"
if grep -q '_missing_dead_symbol' "$tmp/dead-dylib.fixups"; then echo 'discarded dylib import was bound' >&2; exit 1; fi
/usr/bin/codesign -s - -f "$tmp/dead-dylib.dylib"
cat > "$tmp/dead-probe.c" <<'EOF'
#include <dlfcn.h>
#include <unistd.h>
int main(int argc, char **argv) {
  if (argc != 2) return 1;
  void *handle = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
  if (!handle) return 2;
  int (*call)(void) = (int (*)(void))dlsym(handle, "live_call");
  return !call || call() != getpid() || dlclose(handle) != 0;
}
EOF
/usr/bin/clang "$tmp/dead-probe.c" -o "$tmp/dead-probe"
"$tmp/dead-probe" "$tmp/dead-dylib.dylib"
for mode in weak mixed; do
	set -- "$tmp/weak-live.o"
	if [ "$mode" = mixed ]; then set -- "$@" "$tmp/strong-dead.o"; fi
	link_macho -arch arm64 -platform_version macos 11.0 11.0 -syslibroot "$sdk" -dylib -dead_strip -undefined dynamic_lookup -o "$tmp/$mode-import.dylib" "$@" -lSystem
	/usr/bin/ld -arch arm64 -platform_version macos 11.0 11.0 -syslibroot "$sdk" -dylib -dead_strip -undefined dynamic_lookup -o "$tmp/apple-$mode-import.dylib" "$@" -lSystem
	for linker in mld apple; do
		path="$tmp/$mode-import.dylib"; if [ "$linker" = apple ]; then path="$tmp/apple-$mode-import.dylib"; fi
		xcrun dyld_info -fixups "$path" > "$tmp/$linker-$mode.fixups"
		grep '_meh_dead_strip_missing' "$tmp/$linker-$mode.fixups" > "$tmp/$linker-$mode.row"
		if [ "$mode" = weak ]; then grep -q '\[weak-import\]' "$tmp/$linker-$mode.row"
		elif grep -q '\[weak-import\]' "$tmp/$linker-$mode.row"; then echo 'dead strong declaration failed to strengthen import' >&2; exit 1; fi
	done
	validate "$tmp/$mode-import.dylib"
	/usr/bin/codesign -s - -f "$tmp/$mode-import.dylib"
done
cat > "$tmp/weak-import-probe.c" <<'EOF'
#include <dlfcn.h>
#include <string.h>
int main(int argc, char **argv) {
  if (argc != 3) return 1;
  void *handle = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
  if (!strcmp(argv[2], "mixed")) {
    if (handle) { dlclose(handle); return 2; }
    const char *message = dlerror();
    return !message || !strstr(message, "meh_dead_strip_missing");
  }
  if (!handle) return 3;
  void **pointer = (void **)dlsym(handle, "weak_pointer");
  return !pointer || *pointer != 0 || dlclose(handle) != 0;
}
EOF
/usr/bin/clang "$tmp/weak-import-probe.c" -o "$tmp/weak-import-probe"
"$tmp/weak-import-probe" "$tmp/weak-import.dylib" weak
"$tmp/weak-import-probe" "$tmp/mixed-import.dylib" mixed
link_macho -arch arm64 -platform_version macos 11.0 11.0 -syslibroot "$sdk" -dylib -dead_strip -undefined dynamic_lookup -o "$tmp/initialisers.dylib" "$tmp/initialisers.o" -lSystem
validate "$tmp/initialisers.dylib"
/usr/bin/codesign -s - -f "$tmp/initialisers.dylib"
xcrun dyld_info -inits "$tmp/initialisers.dylib" > "$tmp/initialisers.info"
grep -q '\[terminator\]' "$tmp/initialisers.info"
xcrun dyld_info -fixups "$tmp/initialisers.dylib" > "$tmp/initialisers.fixups"
grep -q '_meh_test_terminate' "$tmp/initialisers.fixups"
cat > "$tmp/initialisers-probe.c" <<'EOF'
#include <dlfcn.h>
static int initialised, terminated;
void meh_test_initialise(void) { ++initialised; }
void meh_test_terminate(void) { ++terminated; }
int main(int argc, char **argv) {
  if (argc != 2) return 1;
  void *handle = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
  if (!handle || initialised != 1 || terminated != 0) return 2;
  if (dlclose(handle) != 0) return 3;
  return 0;
}
EOF
/usr/bin/clang -Wl,-export_dynamic "$tmp/initialisers-probe.c" -o "$tmp/initialisers-probe"
"$tmp/initialisers-probe" "$tmp/initialisers.dylib"
link_macho -dynamic -arch arm64 -platform_version macos 11.0 11.0 -syslibroot "$sdk" -dylib -rpath @loader_path -o "$tmp/client.dylib" "$tmp/client.o" -L "$tmp" -ltest -lSystem
validate "$tmp/client.dylib"
xcrun dyld_info -fixups "$tmp/client.dylib" > "$tmp/client.fixups"
grep -q 'libtest/_answer' "$tmp/client.fixups"
grep -q 'libSystem/_getpid' "$tmp/client.fixups"
/usr/bin/codesign -s - -f "$tmp/client.dylib"
cat > "$tmp/client-probe.c" <<'EOF'
#include <dlfcn.h>
#include <unistd.h>
int main(int argc, char **argv) {
  if (argc != 2) return 1;
  void *handle = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
  if (!handle) return 2;
  int (*answer)(void) = (int (*)(void))dlsym(handle, "client_answer");
  int (*pid)(void) = (int (*)(void))dlsym(handle, "client_pid");
  return !answer || !pid || answer() != 42 || pid() != getpid() || dlclose(handle) != 0;
}
EOF
/usr/bin/clang "$tmp/client-probe.c" -o "$tmp/client-probe"
"$tmp/client-probe" "$tmp/client.dylib"
link_macho -dynamic -arch arm64 -platform_version macos 11.0 11.0 -dylib -rpath @loader_path -o "$tmp/direct.dylib" "$tmp/client.o" -needed_library "$tmp/libtest.dylib" "$sdk/usr/lib/libSystem.tbd"
validate "$tmp/direct.dylib"
/usr/bin/codesign -s - -f "$tmp/direct.dylib"
"$tmp/client-probe" "$tmp/direct.dylib"
mkdir -p "$tmp/frameworks/Fixture.framework"
cp "$tmp/libtest.dylib" "$tmp/frameworks/Fixture.framework/Fixture"
link_macho -arch arm64 -platform_version macos 11.0 11.0 -syslibroot "$sdk" -dylib -rpath @loader_path -o "$tmp/custom-framework.dylib" "$tmp/client.o" -lSystem -F"$tmp/frameworks" -framework Fixture
validate "$tmp/custom-framework.dylib"
/usr/bin/codesign -s - -f "$tmp/custom-framework.dylib"
"$tmp/client-probe" "$tmp/custom-framework.dylib"
link_macho -arch arm64 -platform_version macos 11.0 11.0 -syslibroot "$sdk" -dylib -o "$tmp/framework.dylib" "$tmp/framework.o" -lSystem -framework CoreFoundation
validate "$tmp/framework.dylib"
xcrun dyld_info -fixups "$tmp/framework.dylib" > "$tmp/framework.fixups"
grep -q 'CoreFoundation/_CFAbsoluteTimeGetCurrent' "$tmp/framework.fixups"
/usr/bin/codesign -s - -f "$tmp/framework.dylib"
cat > "$tmp/framework-probe.c" <<'EOF'
#include <dlfcn.h>
int main(int argc, char **argv) {
  if (argc != 2) return 1;
  void *handle = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
  if (!handle) return 2;
  double (*time_now)(void) = (double (*)(void))dlsym(handle, "framework_time");
  return !time_now || time_now() < 0 || dlclose(handle) != 0;
}
EOF
/usr/bin/clang "$tmp/framework-probe.c" -o "$tmp/framework-probe"
"$tmp/framework-probe" "$tmp/framework.dylib"
link_macho -arch arm64 -platform_version macos 11.0 11.0 -syslibroot "$sdk" -dylib -o "$tmp/framework-first.dylib" "$tmp/framework.o" -framework CoreFoundation -lSystem
validate "$tmp/framework-first.dylib"
if otool -L "$tmp/framework-first.dylib" | grep -q 'libobjc'; then
	echo 're-export provider became a direct dependency' >&2; exit 1
fi
/usr/bin/codesign -s - -f "$tmp/framework-first.dylib"
"$tmp/framework-probe" "$tmp/framework-first.dylib"
mkdir "$tmp/first" "$tmp/second"
/usr/bin/ar rcs "$tmp/first/libchoice.a" "$tmp/choice.o"
printf 'int choice(void) { return 29; }\n' > "$tmp/choice.c"
/usr/bin/clang -target arm64-apple-macos11 -dynamiclib "$tmp/choice.c" -o "$tmp/second/libchoice.dylib"
link_macho -dynamic -arch arm64 -platform_version macos 11.0 11.0 -syslibroot "$sdk" -dylib -o "$tmp/choice.dylib" "$tmp/choice-client.o" -L"$tmp/first" -L"$tmp/second" -lchoice -lSystem
validate "$tmp/choice.dylib"
/usr/bin/codesign -s - -f "$tmp/choice.dylib"
cat > "$tmp/choice-probe.c" <<'EOF'
#include <dlfcn.h>
int main(int argc, char **argv) {
  if (argc != 2) return 1;
  void *handle = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
  if (!handle) return 2;
  int (*answer)(void) = (int (*)(void))dlsym(handle, "client_answer");
  return !answer || answer() != 19 || dlclose(handle) != 0;
}
EOF
/usr/bin/clang "$tmp/choice-probe.c" -o "$tmp/choice-probe"
"$tmp/choice-probe" "$tmp/choice.dylib"
link_macho -arch arm64 -platform_version macos 11.0 11.0 -dylib -undefined dynamic_lookup -o "$tmp/no-deps.dylib" "$tmp/choice-client.o" "$tmp/first/libchoice.a"
validate "$tmp/no-deps.dylib"
/usr/bin/codesign -s - -f "$tmp/no-deps.dylib"
"$tmp/choice-probe" "$tmp/no-deps.dylib"
mkdir -p "$tmp/sysroot/meh-sdk-search" "$tmp/sysroot/first"
mkdir -p "$tmp/frameworks/Root.framework" "$tmp/sysroot/Test.framework" "$tmp/sysroot/usr/lib"
cat > "$tmp/frameworks/Root.framework/Root.tbd" <<'EOF'
--- !tapi-tbd
tbd-version: 4
targets: [ arm64-macos ]
install-name: '@rpath/libRoot.dylib'
reexported-libraries:
  - targets: [ arm64-macos ]
    libraries: [ '/Test.framework/Versions/A/Test' ]
...
EOF
cat > "$tmp/sysroot/Test.framework/Test.tbd" <<'EOF'
--- !tapi-tbd
tbd-version: 4
targets: [ arm64-macos ]
install-name: '/Test.framework/Versions/A/Test'
exports:
  - targets: [ arm64-macos ]
    symbols: [ _sdk_child ]
reexported-libraries:
  - targets: [ arm64-macos ]
    libraries: [ '/usr/lib/libCycle.dylib' ]
...
EOF
cat > "$tmp/sysroot/usr/lib/libCycle.tbd" <<'EOF'
--- !tapi-tbd
tbd-version: 4
targets: [ arm64-macos ]
install-name: '/usr/lib/libCycle.dylib'
reexported-libraries:
  - targets: [ arm64-macos ]
    libraries: [ '/Test.framework/Versions/A/Test' ]
...
EOF
link_macho -arch arm64 -platform_version macos 11.0 11.0 -syslibroot "$tmp/sysroot" -dylib -o "$tmp/reexport.dylib" "$tmp/reexport.o" -F"$tmp/frameworks" -framework Root
validate "$tmp/reexport.dylib"
xcrun dyld_info -fixups "$tmp/reexport.dylib" > "$tmp/reexport.fixups"
grep -q 'libRoot/_sdk_child' "$tmp/reexport.fixups"
if otool -L "$tmp/reexport.dylib" | grep -Eq 'Test.framework|libCycle'; then
	echo 'transitive re-export became a direct dependency' >&2; exit 1
fi
mkdir -p "$tmp/sysroot/meh-sdk-framework/Fixture.framework"
cp "$tmp/libtest.dylib" "$tmp/sysroot/meh-sdk-framework/Fixture.framework/Fixture"
link_macho -arch arm64 -platform_version macos 11.0 11.0 -syslibroot "$tmp/sysroot" -dylib -rpath @loader_path -o "$tmp/rooted-framework.dylib" "$tmp/client.o" "$sdk/usr/lib/libSystem.tbd" -F/meh-sdk-framework -framework Fixture
validate "$tmp/rooted-framework.dylib"
/usr/bin/codesign -s - -f "$tmp/rooted-framework.dylib"
"$tmp/client-probe" "$tmp/rooted-framework.dylib"
cp "$tmp/first/libchoice.a" "$tmp/sysroot/meh-sdk-search/libchoice.a"
/usr/bin/clang -target arm64-apple-macos11 -c "$tmp/choice.c" -o "$tmp/choice-alt.o"
/usr/bin/ar rcs "$tmp/sysroot/first/libchoice.a" "$tmp/choice-alt.o"
link_macho -arch arm64 -syslibroot "$tmp/sysroot" -dylib -o "$tmp/rooted.dylib" "$tmp/choice-client.o" -L/meh-sdk-search -lchoice "$sdk/usr/lib/libSystem.tbd"
validate "$tmp/rooted.dylib"
/usr/bin/codesign -s - -f "$tmp/rooted.dylib"
"$tmp/choice-probe" "$tmp/rooted.dylib"
(
	cd "$tmp"
	link_macho -arch arm64 -syslibroot "$tmp/sysroot" -dylib -o "$tmp/relative.dylib" "$tmp/choice-client.o" -Lfirst -lchoice "$sdk/usr/lib/libSystem.tbd"
)
validate "$tmp/relative.dylib"
/usr/bin/codesign -s - -f "$tmp/relative.dylib"
"$tmp/choice-probe" "$tmp/relative.dylib"
mkdir -p "$tmp/sysroot$tmp/first"
if link_macho -arch arm64 -syslibroot "$tmp/sysroot" -dylib -undefined dynamic_lookup -o "$tmp/no-fallback.dylib" "$tmp/choice-client.o" -L"$tmp/first" -lchoice > "$tmp/error" 2>&1; then
	echo 'raw search path used despite existing SDK directory' >&2; exit 1
fi
grep -q 'library not found for -lchoice' "$tmp/error"
link_macho -arch arm64 -e _start -o "$tmp/needed" "$tmp/main.o" "$tmp/helper.a" -needed_library "$tmp/libtest.dylib"
otool -L "$tmp/needed" | grep -q '@rpath/libtest.dylib'
link_macho --help > "$tmp/help"
grep -q POOKA "$tmp/help"
if link_macho -arch arm64 -unknown_meh_test -o "$tmp/unsupported" "$tmp/main.o" > "$tmp/error" 2>&1; then
	echo 'unsupported option accepted' >&2; exit 1
fi
grep -q "unsupported Darwin linker option '-unknown_meh_test'" "$tmp/error"
link_macho -arch arm64 -platform_version macos 15 15 -dylib -dead_strip -o "$tmp/absolute.dylib" "$tmp/weak-absolute.o"
xcrun dyld_info -exports "$tmp/absolute.dylib" > "$tmp/exports"
grep -q '0x0000002A.*_weak_absolute.*\[absolute\]' "$tmp/exports"
if grep -q '\[weak-def\]' "$tmp/exports"; then echo 'absolute export kept weak flag' >&2; exit 1; fi
# A debug-only object has no live symbol ranges to map and contributes no
# runtime section. Real object-backed maps are covered by macho_debug_maps_test.
link_macho -arch arm64 -platform_version macos 11 11 -dead_strip -e _start -o "$tmp/debug-only" "$tmp/dead.o" "$tmp/helper.o" "$tmp/debug.o"
validate "$tmp/debug-only"
if /usr/bin/otool -l "$tmp/debug-only" | grep -q '__DWARF'; then
	echo 'debug-only input became runtime data' >&2; exit 1
fi
link_macho -arch arm64 -platform_version macos 11 11 -dead_strip -e _start -o "$tmp/objc-live" "$tmp/dead.o" "$tmp/helper.o" "$tmp/objc-metadata.o" "$tmp/objc-imageinfo.o"
validate "$tmp/objc-live"
/usr/bin/nm "$tmp/objc-live" | grep -q ' _registered_class$'
/usr/bin/otool -l "$tmp/objc-live" | awk '/sectname __objc_imageinfo/ { image = 1; next } image && $1 == "size" { if ($2 != "0x0000000000000008") exit 1; seen++; image = 0 } END { if (seen != 1) exit 1 }'
for name in First Second; do
	cat > "$tmp/objc-$name.m" <<EOF
@protocol MehLinkProtocol
@end
__attribute__((objc_root_class))
@interface MehLink$name <MehLinkProtocol>
+ (int)checkValue:(int)value;
@end
@implementation MehLink$name
+ (int)checkValue:(int)value { return value + 70; }
@end
int invoke$name(void) { return [MehLink$name checkValue:3]; }
EOF
	/usr/bin/clang -target arm64-apple-macos15 -fobjc-msgsend-selector-stubs -c "$tmp/objc-$name.m" -o "$tmp/objc-$name.o"
	/usr/bin/nm -u "$tmp/objc-$name.o" | grep -Fq '_objc_msgSend$checkValue:'
done
cat > "$tmp/objc-probe.c" <<'EOF'
extern void *objc_getClass(const char *);
extern void *objc_getProtocol(const char *);
extern int invokeFirst(void);
extern int invokeSecond(void);
extern int invokeClass(void *, void *, int)
	__asm("_objc_msgSendClass$checkValue:$_OBJC_CLASS_$_MehLinkFirst");
int main(void)
{
	return !(objc_getClass("MehLinkFirst") && objc_getClass("MehLinkSecond") &&
		objc_getProtocol("MehLinkProtocol") && invokeFirst() == 73 && invokeSecond() == 73 &&
		invokeClass(0, 0, 3) == 73);
}
EOF
/usr/bin/clang -target arm64-apple-macos15 -c "$tmp/objc-probe.c" -o "$tmp/objc-probe.o"
link_macho -arch arm64 -platform_version macos 15 15 -syslibroot "$sdk" -dead_strip -adhoc_codesign -e _main -o "$tmp/objc-probe" \
	"$tmp/objc-probe.o" "$tmp/objc-First.o" "$tmp/objc-Second.o" -lobjc -lSystem
validate "$tmp/objc-probe"
/usr/bin/otool -l "$tmp/objc-probe" | awk '/sectname __objc_protolist/ { list = 1; next } list && $1 == "size" { if ($2 != "0x0000000000000008") exit 1; seen++; list = 0 } END { if (seen != 1) exit 1 }'
"$tmp/objc-probe"
if link_macho -arch x86_64 -o "$tmp/unsupported" "$tmp/main.o" > "$tmp/error" 2>&1; then
	echo 'object with the wrong architecture accepted' >&2; exit 1
fi
grep -q 'expected an amd64 Mach-O relocatable object' "$tmp/error"
if link_macho -arch arm64 -o "$tmp/unsupported" "$tmp/main.o" > "$tmp/error" 2>&1; then
	echo 'undefined symbol accepted' >&2; exit 1
fi
grep -q "undefined symbol '_finish'" "$tmp/error"
if link_macho -arch arm64 -o "$tmp/unsupported" "$tmp/main.o" -lnot_present_meh_test > "$tmp/error" 2>&1; then
	echo 'missing library accepted' >&2; exit 1
fi
grep -q 'library not found for -lnot_present_meh_test' "$tmp/error"
if link_macho -arch arm64 -o "$tmp/unsupported" "$tmp/main.o" -framework MissingMehTest > "$tmp/error" 2>&1; then
	echo 'missing framework accepted' >&2; exit 1
fi
grep -q 'framework not found for -framework MissingMehTest' "$tmp/error"
if link_macho -arch arm64 -dylib -undefined dynamic_lookup -o "$tmp/unsupported" "$tmp/choice-client.o" "$tmp/first/libchoice.a" > "$tmp/error" 2>&1; then
	echo 'dylib without SDK version or dependency accepted' >&2; exit 1
fi
grep -q 'dylib without an SDK version requires a loaded dependency' "$tmp/error"
