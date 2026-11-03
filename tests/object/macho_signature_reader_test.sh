#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: macho_signature_reader_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
tmp=$(mktemp -d /tmp/meh-macho-signature-reader.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Signature reader artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
. "$root/tests/object/source_groups.sh"
source_macho_signature_reader=$(object_test_source "$root/tests/object/macho_signature_reader.meh" "$tmp/source-macho_signature_reader")
ruby "$root/tests/object/macho_signature_reader/fixtures.rb" "$tmp"
export MEH_CACHE_DIR="$tmp/cache"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected-leaks"
for backend in '' llvm; do
	MEH_BACKEND="$backend" "$compiler" build "$source_macho_signature_reader" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib -o "$tmp/check"
	for fixture in "$tmp"/good-*.bin; do
		MEH_LEAK=1 "$tmp/check" "$fixture" > "$tmp/actual" 2> "$tmp/leaks"
		cmp "$fixture.expected" "$tmp/actual"; cmp "$tmp/expected-leaks" "$tmp/leaks"
	done
	MEH_LEAK=1 "$tmp/check" "$tmp"/bad-*.bin 2> "$tmp/leaks"
	cmp "$tmp/expected-leaks" "$tmp/leaks"
done
printf 'Mach-O signature reader: versioned directories, nested blobs, unsigned fields and malformed extents pass\n'
