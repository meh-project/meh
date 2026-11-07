#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: private_imported_globals_test.sh COMPILER [STDLIB]}
stdlib=${2:-$root/stdlib}
work=$(mktemp -d /tmp/meh-private-globals.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$work"; else printf 'Private global artefacts: %s\n' "$work" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
cp -R "$root/tests/toolchain/fixtures/private_imported_globals/worker" "$work/"
for order in logger-first worker-first; do
	if [ "$order" = logger-first ]; then printf '@inc ./worker/logger\n@inc ./worker\n' > "$work/main.meh"; else printf '@inc ./worker\n@inc ./worker/logger\n' > "$work/main.meh"; fi
	cat "$root/tests/toolchain/fixtures/private_imported_globals/body.meh" >> "$work/main.meh"
	for backend in native llvm; do
		selection=; [ "$backend" != llvm ] || selection=llvm
		if ! MEH_BACKEND="$selection" MEH_CACHE_DIR="$work/cache" "$compiler" build "$work/main.meh" --stdlib "$stdlib" --static-runtime --static-stdlib --force -o "$work/check" > "$work/$order-$backend.log" 2>&1; then cat "$work/$order-$backend.log" >&2; exit 1; fi
		[ "$("$work/check")" = 'private globals preserve local bindings' ]
	done
done
printf '@inc ./worker/logger\nfn main() { Counter = 3 }\n' > "$work/main.meh"
if "$compiler" check "$work/main.meh" --stdlib "$stdlib" > "$work/reject.log" 2>&1; then exit 1; fi
grep -Fq "cannot assign 'Counter'" "$work/reject.log"
printf '@inc ./worker/logger\nfn main() { println(minimum) }\n' > "$work/main.meh"
if "$compiler" check "$work/main.meh" --stdlib "$stdlib" > "$work/private-read.log" 2>&1; then exit 1; fi
printf 'Private imported globals preserve scalar and tuple locals, module storage and qualified access\n'
