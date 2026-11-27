#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: run.sh COMPILER}
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-enbu.XXXXXX")
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$work"; else printf 'ENBU test artefacts: %s\n' "$work" >&2; fi
}
trap cleanup EXIT
export MEH_CACHE_DIR="$work/cache"
build() {
	"$compiler" build "$@" --stdlib "$root/stdlib" --static-runtime --static-stdlib
}
build "$root/tests/enbu/main.meh" -o "$work/check"
"$work/check" "$work/input.enbu"
build "$root/tools/enbu/main.meh" -o "$work/enbu"
printf 'permission prefs\n' > "$work/metadata"
"$work/enbu" set-meta "$work/input.enbu" policy "$work/metadata" "$work/output.enbu"
"$work/enbu" meta "$work/output.enbu" policy > "$work/read"
cmp "$work/metadata" "$work/read"
cp "$work/output.enbu" "$work/before"
if "$work/enbu" set-meta "$work/output.enbu" foo "$work/metadata" "$work/output.enbu"; then exit 1; fi
cmp "$work/before" "$work/output.enbu"
"$compiler" build "$root/tests/enbu/freestanding/main.meh" --stdlib "$root/stdlib" \
	--target ennui/arm64 --runtime none --format pooka --entry mehfn.FindInBundle -o "$work/freestanding"
test -s "$work/freestanding.pook"
