#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: decimal_test.sh COMPILER}
tmp=$(mktemp -d /tmp/meh-decimal-float.XXXXXX)
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Decimal float artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run() {
	if ! "$@" > "$tmp/command.log" 2>&1; then
		printf 'failed command: %s\n' "$*" >&2; cat "$tmp/command.log" >&2; exit 1
	fi
}
export MEH_CACHE_DIR="$tmp/cache"
run go run "$root/tests/floatbits/reference.go" "$tmp/reference"
cat "$tmp/command.log"
mc=$(sh "$root/scripts/llvm-tool.sh" llvm-mc)
run /usr/bin/clang -target arm64-apple-macos11 -c "$tmp/reference.s" -o "$tmp/apple.o"
run "$mc" -triple=aarch64-apple-macos11 -filetype=obj "$tmp/reference.s" -o "$tmp/llvm.o"
for backend in '' llvm; do
	run env MEH_BACKEND="$backend" "$compiler" build "$root/tests/floatbits/decimal.meh" --stdlib "$root/stdlib" --static-runtime --static-stdlib --strip never -o "$tmp/test" --force
	for control in apple llvm; do
		MEH_FLOAT_REFERENCE="$tmp/reference" MEH_FLOAT_OBJECT="$tmp/$control.o" "$tmp/test"
	done
done
printf 'Decimal binary64: both backends, Go and both assemblers passed\n'
