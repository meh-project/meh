#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
[ "$(uname -s):$(uname -m)" = Linux:x86_64 ] || { echo 'requires Linux amd64' >&2; exit 1; }
cc=${CC:-cc}
timeout=${TIMEOUT:-timeout}
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-linux-signal.XXXXXX")
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$work"; else printf 'Linux signal artefacts: %s\n' "$work" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
fixtures="$root/tests/toolchain/fixtures/linux_signal_handler"
if ! "$cc" -O2 -pthread "$fixtures/main.c" "$fixtures/context.c" "$fixtures/mutex.c" "$fixtures/callback.s" \
	"$root/stdlib/runtime/asm/context_linux_x86_64.s" -o "$work/check" > "$work/build.log" 2>&1; then
	cat "$work/build.log" >&2; exit 1
fi
"$timeout" 10 "$work/check"
