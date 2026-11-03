#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: flush_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
timeout=$(command -v gtimeout || command -v timeout)
tmp=$(mktemp -d /tmp/meh-gzip-flush.XXXXXX)
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Gzip flush artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
for backend in native llvm; do
	selection=; linker=--linker=mld
	if [ "$backend" = llvm ]; then selection=llvm; linker=; fi
	MEH_BACKEND="$selection" MEH_CACHE_DIR="$tmp/cache" "$timeout" -k 2 90 "$compiler" build "$root/tests/gzip/flush.meh" \
		--stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib $linker --force -o "$tmp/check" \
		> "$tmp/$backend-build.log" 2>&1 || { cat "$tmp/$backend-build.log" >&2; exit 1; }
	"$timeout" -k 2 10 "$tmp/check" "$tmp" > "$tmp/$backend.log" 2>&1 || { cat "$tmp/$backend.log" >&2; exit 1; }
	go run "$root/tests/gzip/flush_reference.go" "$tmp"
	# Captured from the retained verified audit compiler and stdlib before sharing.
	(cd "$tmp" && shasum -a 256 -c "$root/tests/gzip/flush.sha256")
	cat "$tmp/$backend.log"
done
