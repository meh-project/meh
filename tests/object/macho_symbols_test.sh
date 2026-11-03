#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: macho_symbols_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
tmp=$(mktemp -d /tmp/meh-macho-symbols.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Mach-O symbol artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
. "$root/tests/object/source_groups.sh"
source_macho_symbols=$(object_test_source "$root/tests/object/macho_symbols.meh" "$tmp/source-macho_symbols")
cat > "$tmp/common.s" <<'ASM'
.comm _pick,8,3
ASM
cat > "$tmp/weak.s" <<'ASM'
.section __DATA,__data
.globl _pick
.weak_definition _pick
_pick:
.quad 7
.subsections_via_symbols
ASM
cat > "$tmp/strong.s" <<'ASM'
.section __DATA,__data
.globl _pick
_pick:
.quad 9
ASM
cat > "$tmp/weak-unsplit.s" <<'ASM'
.section __DATA,__data
.globl _pick
.weak_definition _pick
_pick:
.quad 5
ASM
cat > "$tmp/main.c" <<'C'
extern long pick;
int main(void) { return (int)pick; }
C
cat > "$tmp/weak-reference.c" <<'C'
extern int optional(void) __attribute__((weak_import));
int main(void) { return optional ? optional() : 3; }
C
cat > "$tmp/provider.c" <<'C'
int optional(void) { return 9; }
C
for name in common weak strong weak-unsplit; do /usr/bin/clang -target arm64-apple-macos11 -c "$tmp/$name.s" -o "$tmp/$name.o"; done
/usr/bin/clang -target arm64-apple-macos11 -c "$tmp/weak-reference.c" -o "$tmp/weak-reference.o"
/usr/bin/clang -target arm64-apple-macos11 -c "$tmp/provider.c" -o "$tmp/provider.o"
/usr/bin/ar rcs "$tmp/libprovider.a" "$tmp/provider.o"
if /usr/bin/clang "$tmp/weak-reference.o" -o "$tmp/missing" > "$tmp/missing.log" 2>&1; then
	echo 'Apple ld accepted an unresolved weak import without a provider' >&2; exit 1
fi
/usr/bin/clang "$tmp/weak-reference.o" "$tmp/libprovider.a" -o "$tmp/weak-control"
status=0; "$tmp/weak-control" || status=$?
[ "$status" = 9 ] || { echo 'Apple ld did not extract a weak-import provider' >&2; exit 1; }
for order in 'common weak' 'weak common' 'weak strong'; do
	set -- $order
	/usr/bin/clang "$tmp/main.c" "$tmp/$1.o" "$tmp/$2.o" -o "$tmp/control"
	status=0; "$tmp/control" || status=$?
	expected=7; if [ "$2" = strong ]; then expected=9; fi
	[ "$status" = "$expected" ] || { printf 'Apple ld selected %s for %s\n' "$status" "$order" >&2; exit 1; }
done
for order in 'weak weak-unsplit' 'weak-unsplit weak'; do
	set -- $order
	/usr/bin/clang "$tmp/main.c" "$tmp/$1.o" "$tmp/$2.o" -o "$tmp/control"
	status=0; "$tmp/control" || status=$?
	[ "$status" = 5 ] || { printf 'Apple ld selected %s for %s\n' "$status" "$order" >&2; exit 1; }
done
if /usr/bin/clang "$tmp/main.c" "$tmp/weak-unsplit.o" "$tmp/strong.o" -o "$tmp/control" > "$tmp/duplicate.log" 2>&1; then
	echo 'Apple ld accepted unsplit weak and strong definitions' >&2; exit 1
fi
grep -q 'duplicate symbol' "$tmp/duplicate.log"
export MEH_CACHE_DIR="$tmp/cache" MEH_MACHO_SYMBOL_DIR="$tmp"
for backend in '' llvm; do
	if ! MEH_BACKEND="$backend" "$compiler" build "$source_macho_symbols" --stdlib "$root/stdlib" --static-runtime --static-stdlib --strip never --force -o "$tmp/test" > "$tmp/build.log" 2>&1; then cat "$tmp/build.log" >&2; exit 1; fi
	"$tmp/test"
done
