#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: structured_global_data_test.sh COMPILER}
tmp=$(mktemp -d /tmp/meh-global-data.XXXXXX)
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Global data artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run() {
	if ! "$@" > "$tmp/command.log" 2>&1; then
		printf 'failed command: %s\n' "$*" >&2; cat "$tmp/command.log" >&2; exit 1
	fi
}
export MEH_CACHE_DIR="$tmp/cache"
mc=$(sh "$root/scripts/llvm-tool.sh" llvm-mc)
run go build -o "$tmp/check" "$root/tests/toolchain/global_data_check.go"
run env MEH_BACKEND= "$compiler" build "$root/tests/toolchain/fixtures/structured_global_data/main.meh" --stdlib "$root/stdlib" --static-runtime --static-stdlib --strip never --emit-asm -o "$tmp/test" --force
"$tmp/test"
run /usr/bin/clang -target arm64-apple-macos11 -c "$tmp/test.s" -o "$tmp/apple.o"
run "$mc" -triple=aarch64-apple-macos11 -filetype=obj "$tmp/test.s" -o "$tmp/llvm.o"
for control in apple llvm; do "$tmp/check" "$tmp/$control.o"; done
printf 'Structured globals: runtime values and both assembler object layouts passed\n'
