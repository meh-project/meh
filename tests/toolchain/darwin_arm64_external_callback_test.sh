#!/bin/sh
set -eu
compiler=${1:?usage: darwin_arm64_external_callback_test.sh COMPILER STDLIB}
stdlib=${2:?usage: darwin_arm64_external_callback_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
tmp=$(mktemp -d /tmp/meh-external-callback.XXXXXX)
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'External callback artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run() {
	if ! "$@" > "$tmp/command.log" 2>&1; then
		printf 'External callback command failed: %s\n' "$*" >&2
		cat "$tmp/command.log" >&2; exit 1
	fi
}
mkdir "$tmp/source"
cat > "$tmp/source/exports.meh" <<'MEH'
class CallbackValue { text:string }
fn deliver(done:chan[int64]) { done <- 3 }
fn Run() int64
{
	value = new CallbackValue
	value.text = "callback"
	done = new(chan[int64])
	job = co deliver(done)
	result = <-done
	wait(job)
	close(done); free(done)
	ret result + len(value.text)
}
fn Probe() int64 { ret 11 }
MEH
run env MEH_BACKEND= MEH_CACHE_DIR="$tmp/cache" "$compiler" build "$tmp/source/exports.meh" \
	--stdlib "$stdlib" --static-runtime --static-stdlib --strip never --force -o "$tmp/libcallback.a"
runtime=$(find "$tmp/cache/runtime-static" -name libmeh_runtime.a -type f)
[ -f "$runtime" ] || { printf 'Expected one native runtime archive\n' >&2; exit 1; }
# Use the actual emitted consumer object, excluding the archived runtime. An
# independent Apple link must resolve its address-only cancellation callback
# against either a local definition or a separate dynamic provider.
/usr/bin/ar -p "$tmp/libcallback.a" main.o > "$tmp/consumer.o"
run /usr/bin/xcrun clang -dynamiclib "-Wl,-force_load,$runtime" \
	"-Wl,-install_name,$tmp/runtime.dylib" -o "$tmp/runtime.dylib"
cat > "$tmp/consumer.c" <<'C'
#include "callback.h"
int main(void) { return callback_probe() != 11; }
C
for linkage in embedded external; do
	dependency=$runtime
	if [ "$linkage" = external ]; then dependency="$tmp/runtime.dylib"; fi
	library="$tmp/libcallback-$linkage.dylib"
	run /usr/bin/xcrun clang -dynamiclib "$tmp/consumer.o" "$dependency" \
		"-Wl,-install_name,$library" -o "$library"
	run /usr/bin/xcrun clang -I"$tmp" "$tmp/consumer.c" "$library" -o "$tmp/$linkage"
	run "$tmp/$linkage"
done
printf 'Cancellation callback: emitted object links and loads with embedded and external runtime providers\n'
