#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: boundaries_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
timeout=$(command -v gtimeout || command -v timeout)
tmp=$(mktemp -d /tmp/meh-tar-boundaries.XXXXXX)
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Tar boundary artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/stdlib"
for module in "$root/stdlib"/*; do
	name=${module##*/}
	case "$name" in archive) cp -R "$module" "$tmp/stdlib/archive" ;; *) ln -s "$module" "$tmp/stdlib/$name" ;; esac
done
sed 's/tarMaxEntries:int64 = 100000/tarMaxEntries:int64 = 3/' "$root/stdlib/archive/tar/tar.meh" > "$tmp/stdlib/archive/tar/tar.meh"
for backend in native llvm; do
	mkdir "$tmp/$backend"
	go run "$root/tests/tar/boundaries_reference.go" generate "$tmp/$backend"
	selection=; linker=--linker=mld
	if [ "$backend" = llvm ]; then selection=llvm; linker=; fi
	MEH_BACKEND="$selection" MEH_CACHE_DIR="$tmp/cache" "$timeout" -k 2 90 "$compiler" build "$root/tests/tar/boundaries.meh" \
		--stdlib "$tmp/stdlib" --runtime full --static-runtime --static-stdlib $linker --force -o "$tmp/check" \
		> "$tmp/$backend-build.log" 2>&1 || { cat "$tmp/$backend-build.log" >&2; exit 1; }
	"$timeout" -k 2 30 "$tmp/check" "$tmp/$backend" > "$tmp/$backend.log" 2>&1 || { cat "$tmp/$backend.log" >&2; exit 1; }
	go run "$root/tests/tar/boundaries_reference.go" verify "$tmp/$backend"
	cat "$tmp/$backend.log"
done
