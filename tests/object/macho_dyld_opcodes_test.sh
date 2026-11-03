#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: macho_dyld_opcodes_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
tmp=$(mktemp -d /tmp/meh-macho-dyld-opcodes.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Dyld opcode artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
. "$root/tests/object/source_groups.sh"
source_macho_dyld_opcodes=$(object_test_source "$root/tests/object/macho_dyld_opcodes.meh" "$tmp/source-macho_dyld_opcodes")
ruby "$root/tests/object/macho_dyld_opcodes/fixtures.rb" "$tmp"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected-leaks"
for backend in '' llvm; do
	MEH_BACKEND="$backend" MEH_CACHE_DIR="$tmp/cache" "$compiler" build "$source_macho_dyld_opcodes" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib -o "$tmp/check"
	MEH_LEAK=1 "$tmp/check" "$tmp" > "$tmp/actual" 2> "$tmp/leaks"
	cmp "$tmp/expected" "$tmp/actual"
	cmp "$tmp/expected-leaks" "$tmp/leaks"
done
printf 'Dyld opcode readers: repeat families, state, 64-bit boundaries, invalid streams and zero leaks pass\n'
