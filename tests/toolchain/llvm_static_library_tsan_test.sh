#!/bin/sh
set -eu

mehc=${1:?usage: llvm_static_library_tsan_test.sh COMPILER STDLIB}
stdlib=${2:?usage: llvm_static_library_tsan_test.sh COMPILER STDLIB}
backend=${3:-llvm}
case "$backend" in llvm|darwin-arm64) ;; *) echo 'unsupported test backend' >&2; exit 1 ;; esac
case "$mehc" in /*) ;; *) mehc="$PWD/$mehc" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac

case "$(uname -s):$(uname -m)" in
	Darwin:arm64) ;;
	*) echo 'llvm_static_library_tsan_test: skipped (requires Darwin arm64)' ; exit 0 ;;
esac

timeout=$(command -v gtimeout || command -v timeout)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-llvm-library-tsan.XXXXXX")
keep=0
cleanup()
{
	if [ "$keep" = 1 ]; then
		echo "llvm_static_library_tsan_test: preserving $tmp" >&2
	else
		rm -rf "$tmp"
	fi
}
trap cleanup EXIT HUP INT TERM

fail()
{
	keep=1
	echo "llvm_static_library_tsan_test: $*" >&2
	exit 1
}

mkdir -p "$tmp/library"
cat > "$tmp/library/mehkfile" <<'MEH'
@inc mehk

fn targets()
{
	p = mehk.Project("local/tsan-library-probe")
	l = p.StaticLibrary("probe")
	l.Source("probe.meh")
	mehk.AddProject(p)
}
MEH
cat > "$tmp/library/probe.meh" <<'MEH'
@unsafe
fn AtomicAdd(address:uint64, delta:int64) int64
{
	ret rawAtomicAdd64(address, delta)
}
MEH

MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/cache" "$timeout" -k 10 90 "$mehc" \
	build "$tmp/library" -o "$tmp/library/libprobe.a" --stdlib "$stdlib" \
	--sanitize=thread --force --verbose > "$tmp/build.log" 2>&1 || {
	cat "$tmp/build.log" >&2
	fail 'ThreadSanitizer static-library build failed'
}

if [ "$backend" = llvm ]; then
	grep -Fq 'clang -x ir -c' "$tmp/build.log" || fail 'library IR was not compiled with Clang'
	grep -Fq -- '-fsanitize=thread' "$tmp/build.log" || fail 'library object compile omitted ThreadSanitizer'
else
	if grep -Eq '(^|/)(llvm-mc|opt|llc)( |$)' "$tmp/build.log"; then fail 'direct library invoked an LLVM code generator'; fi
	nm "$tmp/library/libprobe.a" > "$tmp/defined-symbols.log" || fail 'could not inspect direct library symbols'
	grep -Fq '_meh.tsan.func.entry.bridge' "$tmp/defined-symbols.log" || fail 'library lacks direct function instrumentation'
fi
nm -u "$tmp/library/libprobe.a" > "$tmp/symbols.log" || fail 'could not inspect static library symbols'
grep -q 'tsan_atomic64_fetch_add' "$tmp/symbols.log" || fail 'library lacks the instrumented 64-bit atomic call'

cat > "$tmp/consumer.c" <<'C'
#include "probe.h"
#include <stdint.h>
#include <stdio.h>

int main(void)
{
	volatile uint64_t value = 4;
	int64_t result = probe_atomicAdd((uint64_t)&value, 3);
	if (result != 7 || value != 7) return 1;
	puts("thread-sanitized static library ok");
	return 0;
}
C
"$timeout" -k 5 30 clang -fsanitize=thread -I"$tmp/library" "$tmp/consumer.c" \
	"$tmp/library/libprobe.a" -o "$tmp/consumer" > "$tmp/link.log" 2>&1 || {
	cat "$tmp/link.log" >&2
	fail 'C consumer link failed'
}
if TSAN_OPTIONS='abort_on_error=0:halt_on_error=1:exitcode=66' \
	"$timeout" -k 5 15 "$tmp/consumer" > "$tmp/stdout" 2> "$tmp/stderr"; then :
else
	rc=$?
	cat "$tmp/stdout" "$tmp/stderr" >&2
	fail "C consumer failed (exit $rc)"
fi
printf 'thread-sanitized static library ok\n' > "$tmp/expected"
cmp "$tmp/expected" "$tmp/stdout" || fail 'C consumer output differed'
[ ! -s "$tmp/stderr" ] || { cat "$tmp/stderr" >&2; fail 'C consumer wrote unexpected stderr'; }
echo "$backend ThreadSanitizer static library: ok"
