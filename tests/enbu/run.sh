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
cp "$work/input.enbu.signed" "$work/optimised.enbu"
if "$work/enbu" compress-code "$work/optimised.enbu" main "$work/optimised.enbu" > "$work/no-key.log" 2>&1; then exit 1; fi
grep -Fq 'no accepted signing key' "$work/no-key.log"
cmp "$work/input.enbu.signed" "$work/optimised.enbu"
if "$work/enbu" compress-code "$work/input.enbu.exact" main "$work/optimised.enbu" > "$work/exact.log" 2>&1; then exit 1; fi
grep -Fq 'does not permit executable representation changes' "$work/exact.log"
cmp "$work/input.enbu.signed" "$work/optimised.enbu"
if "$work/enbu" compress-code "$work/input.enbu.tampered" main "$work/optimised.enbu" "$work/input.enbu.pub" > "$work/tampered.log" 2>&1; then exit 1; fi
grep -Fq 'digest mismatch for icon' "$work/tampered.log"
cmp "$work/input.enbu.signed" "$work/optimised.enbu"
"$work/enbu" compress-code "$work/optimised.enbu" main "$work/optimised.enbu" "$work/input.enbu.pub"
"$work/check" check-compressed "$work/optimised.enbu"
test "$(wc -c < "$work/optimised.enbu")" -lt "$(wc -c < "$work/input.enbu.signed")"
cp "$work/optimised.enbu" "$work/resource.enbu"
if "$work/enbu" compress-resource "$work/resource.enbu" icon "$work/resource.enbu" > "$work/resource-no-key.log" 2>&1; then exit 1; fi
grep -Fq 'no accepted signing key' "$work/resource-no-key.log"
cmp "$work/optimised.enbu" "$work/resource.enbu"
if "$work/enbu" compress-resource "$work/input.enbu.exact" icon "$work/resource.enbu" > "$work/resource-exact.log" 2>&1; then exit 1; fi
grep -Fq 'does not permit resource representation changes' "$work/resource-exact.log"
cmp "$work/optimised.enbu" "$work/resource.enbu"
"$work/enbu" compress-resource "$work/resource.enbu" icon "$work/resource.enbu" "$work/input.enbu.pub"
"$work/check" check-compressed-resource "$work/resource.enbu"
test "$(wc -c < "$work/resource.enbu")" -lt "$(wc -c < "$work/optimised.enbu")"
cp "$work/input.enbu.projection" "$work/installed.enbu"
if "$work/enbu" project "$work/installed.enbu" "$work/installed.enbu" target wrong-abi "$work/input.enbu.pub" \
	> "$work/incompatible.log" 2>&1; then exit 1; fi
grep -Fq 'no compatible variant for main' "$work/incompatible.log"
cmp "$work/input.enbu.projection" "$work/installed.enbu"
if "$work/enbu" project "$work/installed.enbu" "$work/installed.enbu" target demo-v1 "$work/input.enbu.pub" \
	--feature base > "$work/protected.log" 2>&1; then exit 1; fi
grep -Fq 'projection may not remove platform' "$work/protected.log"
cmp "$work/input.enbu.projection" "$work/installed.enbu"
"$work/enbu" project "$work/installed.enbu" "$work/installed.enbu" target demo-v1 "$work/input.enbu.pub" \
	--feature base --feature fast
"$work/check" check-projection "$work/installed.enbu" "$work/input.enbu.projection"
"$compiler" build "$root/tests/enbu/freestanding/main.meh" --stdlib "$root/stdlib" \
	--target ennui/arm64 --runtime none --format pooka --entry mehfn.FindInBundle -o "$work/freestanding"
test -s "$work/freestanding.pook"
