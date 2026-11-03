#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
MEH=${MEH:-${1:-$ROOT/mehc/mehc}}
WORK=$(mktemp -d /tmp/meh-object-linked.XXXXXX)
trap 'rm -rf "$WORK"' EXIT HUP INT TERM
. "$ROOT/tests/object/source_groups.sh"
source=$(object_test_source "$ROOT/tests/object/linked.meh" "$WORK/unit-source")
cat > "$WORK/image.c" <<'C'
extern int imported(void);
int exported(void) { return imported(); }
C
clang --target=x86_64-linux-gnu -fPIC -c "$WORK/image.c" -o "$WORK/elf.o"
ld.lld -shared "$WORK/elf.o" -o "$WORK/elf.so"
llvm-strip -s "$WORK/elf.so"
clang -dynamiclib -Wl,-undefined,dynamic_lookup "$WORK/image.c" -o "$WORK/macho.dylib"
strip -x "$WORK/macho.dylib"
MEH_OBJECT_IMAGES="$WORK" taskpolicy -m 4096 "$MEH" test "$source" --stdlib "$ROOT/stdlib" --static-runtime --static-stdlib --workers 1 --timeout 30
