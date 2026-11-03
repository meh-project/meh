#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: structured_float_constants_test.sh COMPILER}
tmp=$(mktemp -d /tmp/meh-float-constants.XXXXXX)
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Float constant artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run() {
	if ! "$@" > "$tmp/command.log" 2>&1; then
		printf 'failed command: %s\n' "$*" >&2; cat "$tmp/command.log" >&2; exit 1
	fi
}
export MEH_CACHE_DIR="$tmp/cache"
bound=$(command -v gtimeout || command -v timeout)
run go run "$root/tests/floatbits/reference.go" "$tmp/reference"
run go run "$root/tests/floatbits/constant_reference.go" "$tmp/constants"
for backend in '' llvm; do
	name=${backend:-native}
	run env MEH_BACKEND="$backend" "$bound" -k 5 600 "$compiler" build "$tmp/reference.$name.meh" --stdlib "$root/stdlib" --static-runtime --static-stdlib --strip never -o "$tmp/test" --force
	"$bound" -k 2 15 "$tmp/test"
	run env MEH_BACKEND="$backend" "$bound" -k 5 600 "$compiler" build "$tmp/constants/main.meh" --stdlib "$root/stdlib" --static-runtime --static-stdlib --strip never -o "$tmp/test" --force
	"$bound" -k 2 15 "$tmp/test"
done
printf 'Structured float constants: native and LLVM runtime bit comparisons passed\n'
