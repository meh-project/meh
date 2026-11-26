#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: linux_static_hosted_test.sh COMPILER TARGET SYSROOT [RUNNER]}
target=${2:?Linux target triple required}
sysroot=${3:?Target sysroot required}
runner=${4:-}
readelf=${LLVM_READELF:-llvm-readelf}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
work=$(mktemp -d "${TMPDIR:-/tmp/meh-build}/meh-linux-static.XXXXXX")
trap 'status=$?; if [ "$status" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-0}" = 0 ]; then rm -rf "$work"; else printf "Static-link artefacts: %s\n" "$work" >&2; fi' EXIT
trap 'exit 1' HUP INT TERM
cat > "$work/main.meh" <<'SRC'
@link linux pthread
extern fn test_tls() int64
@impl c test_tls "tls.c"

fn main() int64 { ret test_tls() }
SRC
cat > "$work/tls.c" <<'SRC'
#include <pthread.h>
#include <stdint.h>

_Thread_local int le __attribute__((tls_model("local-exec"))) = 3;
_Thread_local int ie __attribute__((tls_model("initial-exec"))) = 5;
_Thread_local int gd __attribute__((tls_model("global-dynamic"))) = 7;
static _Thread_local int ld __attribute__((tls_model("local-dynamic"))) = 11;

static int read_tls(void) { return le + ie + gd + ld; }
static void set_tls(void) { le += 2; ie += 3; gd += 5; ld += 7; }

static void *worker(void *failure)
{
	if (read_tls() != 26) return failure;
	set_tls();
	return read_tls() == 43 ? 0 : failure;
}

int64_t test_tls(void)
{
	pthread_t thread;
	void *state;
	if (read_tls() != 26) return 1;
	set_tls();
	if (pthread_create(&thread, 0, worker, (void *)1) || pthread_join(thread, &state)) return 2;
	return state != 0 || read_tls() != 43;
}
SRC
for mode in static pie; do
	set -- build "$work/main.meh" --stdlib "$root/stdlib" --target "$target" --sysroot "$sysroot" \
		--runtime full --static-runtime --static-stdlib --linker mld --force -v -o "$work/$mode"
	if [ "$mode" = static ]; then set -- "$@" --static; fi
	if [ -n "${MEH_TEST_CC:-}" ]; then set -- "$@" --cc "$MEH_TEST_CC"; fi
	if ! "$compiler" "$@" > "$work/$mode.log" 2>&1; then tail -40 "$work/$mode.log" >&2; exit 1; fi
	grep -Fq 'mld (in-process)' "$work/$mode.log"
	"$readelf" -W -h -l "$work/$mode" > "$work/$mode.elf"
	grep -q '^[[:space:]]*TLS[[:space:]]' "$work/$mode.elf"
	if [ "$mode" = static ]; then
		grep -Eq 'Type:[[:space:]]+EXEC' "$work/$mode.elf"
		if grep -Eq '^[[:space:]]*(INTERP|DYNAMIC)[[:space:]]' "$work/$mode.elf"; then
			echo 'Static executable has dynamic program headers' >&2
			exit 1
		fi
	else
		grep -Eq 'Type:[[:space:]]+DYN' "$work/$mode.elf"
		grep -Eq '^[[:space:]]*INTERP[[:space:]]' "$work/$mode.elf"
	fi
	if [ -n "$runner" ]; then "$runner" "$work/$mode"; else "$work/$mode"; fi
	printf 'PASS %s %s hosted ELF and thread-local isolation\n' "$target" "$mode"
done
