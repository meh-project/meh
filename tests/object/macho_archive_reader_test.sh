#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: macho_archive_reader_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
tmp=$(mktemp -d /tmp/meh-macho-archive-reader.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Mach-O archive reader artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
. "$root/tests/object/source_groups.sh"
source_macho_archive_reader=$(object_test_source "$root/tests/object/macho_archive_reader.meh" "$tmp/source-macho_archive_reader")
export MEH_CACHE_DIR="$tmp/cache"
if ! MEH_BACKEND= "$compiler" build "$source_macho_archive_reader" --stdlib "$root/stdlib" --static-runtime --static-stdlib --strip never --force -o "$tmp/test" > "$tmp/build.log" 2>&1; then
	cat "$tmp/build.log" >&2; exit 1
fi
archive=$(rg --files "$tmp/cache/runtime-static" | sed -n '/\/libmeh_runtime\.a$/p')
[ -f "$archive" ] || { echo 'Mach-O archive reader: runtime archive missing or ambiguous' >&2; exit 1; }
"$tmp/test" "$archive"
