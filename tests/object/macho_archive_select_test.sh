#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: macho_archive_select_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
tmp=$(mktemp -d /tmp/meh-macho-archive-select.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Mach-O archive selection artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
. "$root/tests/object/source_groups.sh"
source_macho_archive_select=$(object_test_source "$root/tests/object/macho_archive_select.meh" "$tmp/source-macho_archive_select")
cat > "$tmp/main.c" <<'C'
extern int a(void); int main(void) { return a(); }
C
cat > "$tmp/a.c" <<'C'
extern int b(void); int a(void) { return b(); }
C
cat > "$tmp/b.c" <<'C'
extern int c(void); int b(void) { return c(); }
C
cat > "$tmp/c.c" <<'C'
int c(void) { return 9; }
C
cat > "$tmp/optional.c" <<'C'
extern int optional(void) __attribute__((weak_import)); int main(void) { return optional ? optional() : 3; }
C
cat > "$tmp/provider.c" <<'C'
int optional(void) { return 9; }
C
cat > "$tmp/commonmain.c" <<'C'
extern long pick; int main(void) { return (int)pick; }
C
cat > "$tmp/common.s" <<'ASM'
.comm _pick,8,3
ASM
cat > "$tmp/bigcommon.s" <<'ASM'
.comm _pick,16,4
ASM
cat > "$tmp/pick.s" <<'ASM'
.section __DATA,__data
.globl _pick
_pick: .quad 7
.subsections_via_symbols
ASM
cat > "$tmp/weak-pick.s" <<'ASM'
.section __DATA,__data
.globl _pick
.weak_definition _pick
_pick: .quad 5
.subsections_via_symbols
ASM
cat > "$tmp/weak-seven.s" <<'ASM'
.section __DATA,__data
.globl _pick
.weak_definition _pick
_pick: .quad 7
.subsections_via_symbols
ASM
for name in main a b c optional provider commonmain; do /usr/bin/clang -target arm64-apple-macos11 -c "$tmp/$name.c" -o "$tmp/$name.o"; done
for name in common bigcommon pick weak-pick weak-seven; do /usr/bin/clang -target arm64-apple-macos11 -c "$tmp/$name.s" -o "$tmp/$name.o"; done
/usr/bin/ar rcs "$tmp/libA.a" "$tmp/a.o" "$tmp/c.o"
/usr/bin/ar rcs "$tmp/libB.a" "$tmp/b.o"
/usr/bin/ar rcs "$tmp/libOpt.a" "$tmp/provider.o"
/usr/bin/ar rcs "$tmp/libPick.a" "$tmp/pick.o"
/usr/bin/ar rcs "$tmp/libBigCommon.a" "$tmp/bigcommon.o"
/usr/bin/ar rcs "$tmp/libMixed.a" "$tmp/bigcommon.o" "$tmp/provider.o"
/usr/bin/ar rcs "$tmp/libCommonFirst.a" "$tmp/bigcommon.o" "$tmp/pick.o" "$tmp/provider.o"
/usr/bin/ar rcs "$tmp/libStrongFirst.a" "$tmp/pick.o" "$tmp/bigcommon.o" "$tmp/provider.o"
/usr/bin/ar rcs "$tmp/libWeak.a" "$tmp/weak-pick.o"
/usr/bin/ar rcs "$tmp/libWeakSeven.a" "$tmp/weak-seven.o"
/usr/bin/clang "$tmp/main.o" "$tmp/libA.a" "$tmp/libB.a" -o "$tmp/control"
status=0; "$tmp/control" || status=$?; [ "$status" = 9 ] || { echo 'Apple ld failed cross-archive rescan' >&2; exit 1; }
/usr/bin/clang "$tmp/optional.o" "$tmp/libOpt.a" -o "$tmp/control"
status=0; "$tmp/control" || status=$?; [ "$status" = 9 ] || { echo 'Apple ld failed weak import extraction' >&2; exit 1; }
/usr/bin/clang "$tmp/commonmain.o" "$tmp/common.o" "$tmp/libPick.a" -o "$tmp/control"
status=0; "$tmp/control" || status=$?; [ "$status" = 7 ] || { echo 'Apple ld failed common replacement' >&2; exit 1; }
/usr/bin/clang "$tmp/commonmain.o" "$tmp/weak-pick.o" "$tmp/libPick.a" -o "$tmp/control"
status=0; "$tmp/control" || status=$?; [ "$status" = 5 ] || { echo 'Apple ld extracted over an existing weak definition' >&2; exit 1; }
/usr/bin/clang "$tmp/commonmain.o" "$tmp/libMixed.a" -Wl,-map,"$tmp/mixed.map" -o "$tmp/control"
grep -q 'libMixed.a(bigcommon.o)' "$tmp/mixed.map" || { echo 'Apple ld did not extract an unindexed common' >&2; exit 1; }
/usr/bin/clang "$tmp/commonmain.o" "$tmp/libCommonFirst.a" -Wl,-map,"$tmp/common-first.map" -o "$tmp/control" 2> "$tmp/common-first.log"
grep -q 'libCommonFirst.a(bigcommon.o)' "$tmp/common-first.map"
grep -q 'libCommonFirst.a(pick.o)' "$tmp/common-first.map"
/usr/bin/clang "$tmp/commonmain.o" "$tmp/libStrongFirst.a" -Wl,-map,"$tmp/strong-first.map" -o "$tmp/control"
grep -q 'libStrongFirst.a(pick.o)' "$tmp/strong-first.map"
if grep -q 'libStrongFirst.a(bigcommon.o)' "$tmp/strong-first.map"; then echo 'Apple ld extracted a common after its strong definition' >&2; exit 1; fi
/usr/bin/clang "$tmp/commonmain.o" -Wl,-force_load,"$tmp/libWeak.a" "$tmp/weak-seven.o" -o "$tmp/control"
status=0; "$tmp/control" || status=$?; [ "$status" = 5 ] || { echo 'Apple ld ignored force-load input order' >&2; exit 1; }
/usr/bin/clang "$tmp/commonmain.o" "$tmp/weak-seven.o" -Wl,-force_load,"$tmp/libWeak.a" -o "$tmp/control"
status=0; "$tmp/control" || status=$?; [ "$status" = 7 ] || { echo 'Apple ld ignored explicit-object input order' >&2; exit 1; }
/usr/bin/clang "$tmp/commonmain.o" -Wl,-force_load,"$tmp/libWeak.a" -Wl,-force_load,"$tmp/libWeakSeven.a" -o "$tmp/control"
status=0; "$tmp/control" || status=$?; [ "$status" = 5 ] || { echo 'Apple ld ignored forced archive order' >&2; exit 1; }
/usr/bin/clang "$tmp/commonmain.o" -Wl,-force_load,"$tmp/libWeakSeven.a" -Wl,-force_load,"$tmp/libWeak.a" -o "$tmp/control"
status=0; "$tmp/control" || status=$?; [ "$status" = 7 ] || { echo 'Apple ld ignored reversed forced archive order' >&2; exit 1; }
export MEH_CACHE_DIR="$tmp/cache" MEH_MACHO_ARCHIVE_DIR="$tmp"
for backend in '' llvm; do
	if ! MEH_BACKEND="$backend" "$compiler" build "$source_macho_archive_select" --stdlib "$root/stdlib" --static-runtime --static-stdlib --strip never --force -o "$tmp/test" > "$tmp/build.log" 2>&1; then cat "$tmp/build.log" >&2; exit 1; fi
	MEH_MACHO_RUNTIME_ARCHIVE=$(rg --files "$tmp/cache/runtime-static" | sed -n '/\/libmeh_runtime\.a$/p')
	[ -f "$MEH_MACHO_RUNTIME_ARCHIVE" ] || { echo 'Mach-O archive selection: runtime archive missing or ambiguous' >&2; exit 1; }
	export MEH_MACHO_RUNTIME_ARCHIVE
	"$tmp/test"
done
