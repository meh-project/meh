#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:-$root/mehc/mehc}
tmp=$(mktemp -d /tmp/meh-build-shadow.XXXXXX)
trap 'status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf "Build shadow artefacts: %s\n" "$tmp" >&2; fi' EXIT HUP INT TERM
fixture=$root/tests/toolchain/fixtures/build_shadow/main.meh
printf '11 23 local 65\n12 22 local 64\n' > "$tmp/expected"
for backend in native llvm; do
	selection=
	if [ "$backend" = llvm ]; then selection=llvm; fi
	MEH_BACKEND="$selection" MEH_CACHE_DIR="$tmp/cache-$backend" "$compiler" build "$fixture" \
		--stdlib "$root/stdlib" --static-runtime --static-stdlib --force -o "$tmp/$backend" > "$tmp/$backend.log" 2>&1 || { cat "$tmp/$backend.log" >&2; exit 1; }
	"$tmp/$backend" > "$tmp/$backend.out"
	cmp "$tmp/expected" "$tmp/$backend.out"
done
"$compiler" script --stdlib "$root/stdlib" "$fixture" > "$tmp/script.out"
cmp "$tmp/expected" "$tmp/script.out"
printf 'Build namespace shadowing: native, LLVM and script passed\n'
