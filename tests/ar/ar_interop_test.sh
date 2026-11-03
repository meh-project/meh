#!/bin/sh
# Verifies regular archive output against LLVM and the platform archiver, then
# parses an LLVM GNU archive through the public ar module.
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
MEH=${MEH:-${1:-$ROOT/mehc/mehc}}
[ "$#" -le 1 ] || { echo "usage: $0 [path/to/mehc]" >&2; exit 2; }
[ -x "$MEH" ] || { echo "ar interop: mehc not found at $MEH" >&2; exit 1; }
command -v llvm-ar >/dev/null 2>&1 || { echo "ar interop: llvm-ar not found" >&2; exit 1; }
command -v ar >/dev/null 2>&1 || { echo "ar interop: system ar not found" >&2; exit 1; }
command -v taskpolicy >/dev/null 2>&1 || { echo "ar interop: taskpolicy is required for the 4 GiB memory limit" >&2; exit 1; }

WORK=$(mktemp -d /tmp/meh-ar-interop.XXXXXX)
trap 'rm -rf "$WORK"' EXIT HUP INT TERM

# taskpolicy applies a kernel-enforced per-process memory limit in MiB. Its
# child processes inherit the policy, covering mehc, LLVM and the test binary.
AR_MEMORY_LIMIT_MIB=4096

printf '%s\n' 'int fixture(void) { return 7; }' > "$WORK/fixture.c"
clang -c "$WORK/fixture.c" -o "$WORK/fixture.o"
llvm-ar --format=gnu rcsD "$WORK/fixture.a" "$WORK/fixture.o"
ar rcs "$WORK/darwin-fixture.a" "$WORK/fixture.o"

MEH_AR_GNU_FIXTURE="$WORK/fixture.a" \
MEH_AR_DARWIN_FIXTURE="$WORK/darwin-fixture.a" \
taskpolicy -m "$AR_MEMORY_LIMIT_MIB" "$MEH" test "$ROOT/tests/ar/verify.meh" --timeout 20

taskpolicy -m "$AR_MEMORY_LIMIT_MIB" "$MEH" build "$ROOT/tests/ar/emit.meh" -o "$WORK/emit" --force >/dev/null
printf '%s\n' 'int fixture(void) { return 7; }' > "$WORK/link-fixture.c"
clang -c "$WORK/link-fixture.c" -o "$WORK/link-fixture.o"
MEH_AR_GNU_OUT="$WORK/meh-gnu.a" \
MEH_AR_DARWIN_OUT="$WORK/meh-darwin.a" \
MEH_AR_COFF_OUT="$WORK/meh-coff.a" \
	MEH_AR_OBJECT="$WORK/link-fixture.o" \
	MEH_AR_SYMBOL="_fixture" \
	taskpolicy -m "$AR_MEMORY_LIMIT_MIB" "$WORK/emit"
for archive in "$WORK/meh-gnu.a" "$WORK/meh-darwin.a" "$WORK/meh-coff.a"
do
	llvm-ar t "$archive" >/dev/null
	ar -t "$archive" >/dev/null
done
printf '%s\n' 'int fixture(void); int main(void) { return fixture() != 7; }' > "$WORK/consumer.c"
case "$(uname -s)" in
Darwin)
	clang "$WORK/consumer.c" "$WORK/meh-darwin.a" -o "$WORK/consumer"
	;;
*)
	clang "$WORK/consumer.c" "$WORK/meh-gnu.a" -o "$WORK/consumer"
	;;
esac
"$WORK/consumer"

echo "ar interop: ok"
