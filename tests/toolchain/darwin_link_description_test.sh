#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?compiler path required}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-darwin-link-description.XXXXXX")
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Darwin link description artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
for backend in '' llvm; do
	if ! MEH_BACKEND="$backend" MEH_CACHE_DIR="$tmp/cache" "$compiler" build "$root/tests/toolchain/fixtures/darwin_link_unit.meh" --stdlib "$root/stdlib" --static-runtime --static-stdlib --strip never -o "$tmp/test" --force > "$tmp/build.log" 2>&1; then
		cat "$tmp/build.log" >&2; exit 1
	fi
	"$tmp/test"
done
