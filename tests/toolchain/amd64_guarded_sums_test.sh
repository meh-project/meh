#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: amd64_guarded_sums_test.sh COMPILER [STDLIB]}
stdlib=${2:-$root/stdlib}
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-amd64-guarded.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$work"; else printf 'Guarded sum artefacts: %s\n' "$work" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run() { if ! "$@" > "$work/command.log" 2>&1; then cat "$work/command.log" >&2; exit 1; fi; }
cp "$root/tests/toolchain/fixtures/amd64_guarded_sums/main.meh" "$work/main.meh"
cp "$root/tests/toolchain/fixtures/amd64_guarded_sums/driver.c" "$work/driver.c"
timeout=$(command -v gtimeout || command -v timeout)
case "$(uname -s):$(uname -m)" in Darwin:*) target=darwin/amd64;; Linux:x86_64) target=linux/amd64;; *) exit 1;; esac
for pipeline in legacy registers; do
	run env MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 MEH_AMD64_PIPELINE="$pipeline" MEH_CACHE_DIR="$work/cache" "$compiler" build "$work/main.meh" --stdlib "$stdlib" --target "$target" --force -o "$work/guarded.o"
	extra=; [ "$pipeline" != legacy ] || extra=-DFINITE_ONLY
	case "$target" in darwin/*) run /usr/bin/clang -arch x86_64 -O2 -Wall -Wextra -Werror $extra "$work/driver.c" "$work/guarded.o" -o "$work/check";; *) run "${CC:-cc}" -O2 -Wall -Wextra -Werror $extra "$work/driver.c" "$work/guarded.o" -o "$work/check";; esac
	run "$timeout" -k 2 30 "$work/check"; cat "$work/command.log"
done
for target in linux/amd64 freebsd/amd64 netbsd/amd64 openbsd/amd64; do
	run env MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 MEH_AMD64_PIPELINE=registers MEH_CACHE_DIR="$work/cache" "$compiler" build "$work/main.meh" --stdlib "$stdlib" --target "$target" --force -o "$work/guarded.o"
done
