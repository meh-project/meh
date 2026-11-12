#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: amd64_scalar_calls_test.sh COMPILER [STDLIB]}
stdlib=${2:-$root/stdlib}
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-amd64-calls.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$work"; else printf 'Scalar call artefacts: %s\n' "$work" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run() { if ! "$@" > "$work/command.log" 2>&1; then cat "$work/command.log" >&2; exit 1; fi; }
cp "$root/tests/toolchain/fixtures/amd64_scalar_calls/main.meh" "$work/main.meh"
cp "$root/tests/toolchain/fixtures/amd64_scalar_calls/preserved.h" "$work/preserved.h"
cp "$root/tests/toolchain/fixtures/amd64_scalar_calls/preserved.S" "$work/preserved.S"
cp "$root/tests/toolchain/fixtures/amd64_scalar_calls/driver.c" "$work/driver.c"
cp "$root/tests/toolchain/fixtures/amd64_scalar_calls/interposition.c" "$work/interposition.c"
timeout=$(command -v gtimeout || command -v timeout)
case "$(uname -s):$(uname -m)" in Darwin:*) target=darwin/amd64;; Linux:x86_64) target=linux/amd64;; *) exit 1;; esac
for pipeline in legacy registers; do
	run env MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 MEH_AMD64_PIPELINE="$pipeline" MEH_CACHE_DIR="$work/cache" "$compiler" build "$work/main.meh" --stdlib "$stdlib" --target "$target" --force -o "$work/calls.o"
	if [ "$pipeline" = registers ]; then
		run nm "$work/calls.o"
		for helper in fpOver fpNarrow fpConvert; do grep -q "private.calls.$helper" "$work/command.log"; done
		if grep -q 'private.calls.fpBoundary' "$work/command.log"; then cat "$work/command.log" >&2; exit 1; fi
	fi
	case "$target" in darwin/*) run /usr/bin/clang -arch x86_64 -O2 -frounding-math -ffp-contract=off -Wall -Wextra -Werror "$work/driver.c" "$work/preserved.S" "$work/calls.o" -o "$work/check";; *) run "${CC:-cc}" -O2 -frounding-math -ffp-contract=off -Wall -Wextra -Werror "$work/driver.c" "$work/preserved.S" "$work/calls.o" -lm -o "$work/check";; esac
	run "$timeout" -k 2 30 "$work/check"; cat "$work/command.log"
	if [ "$target" = linux/amd64 ]; then
		run "${CC:-cc}" -shared "$work/calls.o" -o "$work/libcalls.so"
		run "${CC:-cc}" -O2 -Wall -Wextra -Werror "$work/interposition.c" "$work/preserved.S" -L"$work" -lcalls "-Wl,-rpath,$work" -o "$work/interposition"
		run "$timeout" -k 2 30 "$work/interposition"; cat "$work/command.log"
	fi
done
for target in linux/amd64 freebsd/amd64 netbsd/amd64 openbsd/amd64; do
	run env MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 MEH_AMD64_PIPELINE=registers MEH_CACHE_DIR="$work/cache" "$compiler" build "$work/main.meh" --stdlib "$stdlib" --target "$target" --force -o "$work/calls.o"
done
