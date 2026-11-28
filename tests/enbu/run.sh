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
"$work/enbu" verify "$work/input.enbu.exact" > "$work/verified-hash"
grep -Fxq 'HASH verified' "$work/verified-hash"
grep -Fxq 'hashed "main"' "$work/verified-hash"
if "$work/enbu" verify "$work/input.enbu.exact" --key "$work/input.enbu.pub" > "$work/verified" 2> "$work/verify-error"; then exit 1; fi
test ! -s "$work/verified"
grep -Fq 'bundle has no signature or seal' "$work/verify-error"
"$work/enbu" verify "$work/input.enbu.selective" --key "$work/input.enbu.pub" > "$work/verified-sign"
"$work/enbu" verify "$work/input.enbu.signed" --key "$work/input.enbu.pub" > "$work/verified-seal"
grep -Fxq 'SIGN verified' "$work/verified-sign"
grep -Fxq 'SEAL verified' "$work/verified-seal"
grep -Fxq 'authenticated "main"' "$work/verified-seal"
grep -E '^manifest [0-9a-f]{64}$' "$work/verified-sign" > "$work/expected-identity"
grep -Fxf "$work/expected-identity" "$work/verified-seal" >/dev/null
if "$work/enbu" verify "$work/input.enbu.tampered" --key "$work/input.enbu.pub" > "$work/verified" 2> "$work/verify-error"; then exit 1; fi
test ! -s "$work/verified"
grep -Fq 'digest mismatch for icon' "$work/verify-error"
printf 'permission prefs\n' > "$work/metadata"
cp "$work/input.enbu" "$work/keyed-edit.enbu"
if "$work/enbu" set-meta "$work/keyed-edit.enbu" policy "$work/metadata" "$work/keyed-edit.enbu" \
	--key "$work/input.enbu.pub" > "$work/meta-unsigned.log" 2>&1; then
	printf '%s\n' 'Keyed metadata edit accepted an unsigned bundle' >&2
	exit 1
fi
grep -Fq 'bundle has no signature or seal' "$work/meta-unsigned.log"
cmp "$work/input.enbu" "$work/keyed-edit.enbu"
if "$work/enbu" compress-resource "$work/keyed-edit.enbu" foo "$work/keyed-edit.enbu" \
	"$work/input.enbu.pub" > "$work/compress-unsigned.log" 2>&1; then
	printf '%s\n' 'Keyed compression accepted an unsigned bundle' >&2
	exit 1
fi
grep -Fq 'bundle has no signature or seal' "$work/compress-unsigned.log"
cmp "$work/input.enbu" "$work/keyed-edit.enbu"
"$work/enbu" compress-resource "$work/input.enbu" foo "$work/unsigned-resource.enbu"
"$work/enbu" set-meta "$work/input.enbu" policy "$work/metadata" "$work/output.enbu"
"$work/enbu" meta "$work/output.enbu" policy > "$work/read"
cmp "$work/metadata" "$work/read"
cp "$work/output.enbu" "$work/before"
if "$work/enbu" set-meta "$work/output.enbu" foo "$work/metadata" "$work/output.enbu"; then exit 1; fi
cmp "$work/before" "$work/output.enbu"
cp "$work/input.enbu.projection" "$work/mutable.enbu"
if "$work/enbu" set-meta "$work/mutable.enbu" policy "$work/metadata" "$work/mutable.enbu" > "$work/meta-no-key.log" 2>&1; then exit 1; fi
grep -Fq 'no accepted signing key' "$work/meta-no-key.log"
cmp "$work/input.enbu.projection" "$work/mutable.enbu"
dd if=/dev/zero of="$work/wrong.pub" bs=32 count=1 2>/dev/null
if "$work/enbu" set-meta "$work/mutable.enbu" policy "$work/metadata" "$work/mutable.enbu" \
	--key "$work/wrong.pub" > "$work/meta-wrong-key.log" 2>&1; then exit 1; fi
grep -Fq 'no accepted signing key' "$work/meta-wrong-key.log"
cmp "$work/input.enbu.projection" "$work/mutable.enbu"
if "$work/enbu" set-meta "$work/input.enbu.metadata-tampered" policy "$work/metadata" "$work/mutable.enbu" \
	--key "$work/input.enbu.pub" > "$work/meta-tampered.log" 2>&1; then exit 1; fi
grep -Fq 'digest mismatch for platform' "$work/meta-tampered.log"
cmp "$work/input.enbu.projection" "$work/mutable.enbu"
"$work/enbu" set-meta "$work/mutable.enbu" policy "$work/metadata" "$work/mutable.enbu" --key "$work/input.enbu.pub"
"$work/enbu" meta "$work/mutable.enbu" policy > "$work/read"
cmp "$work/metadata" "$work/read"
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
"$work/enbu" project "$work/input.enbu.tuning" "$work/tuned.enbu" target demo-v1 "$work/input.enbu.pub" \
	--feature base --feature fast --tuning large
cmp "$work/input.enbu.tuned-projection" "$work/tuned.enbu"
"$work/enbu" verify "$work/tuned.enbu" --key "$work/input.enbu.pub" --target target demo-v1 --feature base --feature fast > "$work/verified-projection"
grep -Fxq 'PROJECTION verified' "$work/verified-projection"
grep -Fxq 'authenticated "z-tied"' "$work/verified-projection"
if "$work/enbu" project "$work/input.enbu.tuning" "$work/tuned.enbu" target demo-v1 "$work/input.enbu.pub" \
	--tuning large --tuning small > "$work/duplicate-tuning.log" 2>&1; then exit 1; fi
grep -Fq 'projection tuning may only be specified once' "$work/duplicate-tuning.log"
cmp "$work/input.enbu.tuned-projection" "$work/tuned.enbu"
cp "$work/installed.enbu" "$work/installed-before.enbu"
if "$work/enbu" set-meta "$work/installed.enbu" policy "$work/metadata" "$work/installed.enbu" \
	--key "$work/input.enbu.pub" > "$work/meta-projection-required.log" 2>&1; then exit 1; fi
grep -Fq 'missing required entry' "$work/meta-projection-required.log"
cmp "$work/installed-before.enbu" "$work/installed.enbu"
if "$work/enbu" set-meta "$work/installed.enbu" policy "$work/metadata" "$work/installed.enbu" \
	--key "$work/input.enbu.pub" --target target demo-v1 --feature base > "$work/meta-projection-incompatible.log" 2>&1; then exit 1; fi
grep -Fq 'projection retains incompatible variant platform' "$work/meta-projection-incompatible.log"
cmp "$work/installed-before.enbu" "$work/installed.enbu"
"$work/enbu" set-meta "$work/installed.enbu" policy "$work/metadata" "$work/installed.enbu" \
	--key "$work/input.enbu.pub" --target target demo-v1 --feature base --feature fast
"$work/enbu" meta "$work/installed.enbu" policy > "$work/read"
cmp "$work/metadata" "$work/read"
"$work/check" check-projection "$work/installed.enbu" "$work/input.enbu.projection"
"$work/enbu" project "$work/input.enbu.compress-projection" "$work/projected-compression.enbu" \
	target demo-v1 "$work/input.enbu.pub" --feature fast
cp "$work/projected-compression.enbu" "$work/projected-before.enbu"
if "$work/enbu" compress-code "$work/projected-compression.enbu" main "$work/projected-compression.enbu" \
	"$work/input.enbu.pub" > "$work/compress-needs-target.log" 2>&1; then exit 1; fi
grep -Fq 'missing required entry alternate' "$work/compress-needs-target.log"
cmp "$work/projected-before.enbu" "$work/projected-compression.enbu"
if "$work/enbu" compress-resource "$work/projected-compression.enbu" icon "$work/projected-compression.enbu" \
	--key "$work/input.enbu.pub" --target target demo-v1 > "$work/compress-needs-feature.log" 2>&1; then exit 1; fi
grep -Fq 'projection retains incompatible variant main' "$work/compress-needs-feature.log"
cmp "$work/projected-before.enbu" "$work/projected-compression.enbu"
"$work/enbu" compress-code "$work/projected-compression.enbu" main "$work/projected-compression.enbu" \
	"$work/input.enbu.pub" --target target demo-v1 --feature fast
"$work/enbu" compress-resource "$work/projected-compression.enbu" icon "$work/projected-compression.enbu" \
	--target target demo-v1 --feature fast --key "$work/input.enbu.pub"
"$work/check" check-projected-compression "$work/projected-compression.enbu" "$work/input.enbu.compress-projection"
test "$(wc -c < "$work/projected-compression.enbu")" -lt "$(wc -c < "$work/projected-before.enbu")"
"$work/enbu" extract "$work/input.enbu.extract" application "$work/extracted.enbu" --key "$work/input.enbu.pub"
cmp "$work/input.enbu.application" "$work/extracted.enbu"
"$work/enbu" extract "$work/input.enbu.extract" wrapped "$work/extracted.encl" --key "$work/input.enbu.pub"
cmp "$work/input.enbu.executable" "$work/extracted.encl"
"$work/enbu" extract-form "$work/input.enbu.extract" wrapped "$work/extracted.form" --key "$work/input.enbu.pub"
cmp "$work/input.enbu.wrapped" "$work/extracted.form"
"$work/enbu" extract-form "$work/input.enbu.extract" application "$work/extracted-app.form" --key "$work/input.enbu.pub"
cmp "$work/input.enbu.application" "$work/extracted-app.form"
if "$work/enbu" extract-form "$work/input.enbu.extract" unlisted "$work/extracted.form" --key "$work/input.enbu.pub" > "$work/extract-no-form.log" 2>&1; then exit 1; fi
grep -Fq 'named object is not a nested form' "$work/extract-no-form.log"
if "$work/enbu" extract-form "$work/input.enbu.extract" wrapped "$work/extracted.form" > "$work/extract-form-needs-key.log" 2>&1; then exit 1; fi
grep -Fq 'no accepted signing key' "$work/extract-form-needs-key.log"
if "$work/enbu" extract-form "$work/input.enbu.extract-tampered" wrapped "$work/extracted.form" --key "$work/input.enbu.pub" > "$work/extract-form-tampered.log" 2>&1; then exit 1; fi
grep -Fq 'digest mismatch for wrapped' "$work/extract-form-tampered.log"
cmp "$work/input.enbu.wrapped" "$work/extracted.form"
cp "$work/input.enbu.extract" "$work/extract-source.enbu"
if "$work/enbu" extract "$work/input.enbu.extract" wrapped "$work/input.enbu.extract" --key "$work/input.enbu.pub" > "$work/extract-same-file.log" 2>&1; then exit 1; fi
grep -Fq 'extraction output is the source archive' "$work/extract-same-file.log"
cmp "$work/extract-source.enbu" "$work/input.enbu.extract"
if "$work/enbu" extract "$work/input.enbu.extract" unlisted "$work/extracted.encl" --key "$work/input.enbu.pub" > "$work/extract-unlisted.log" 2>&1; then exit 1; fi
grep -Fq 'requested object is not authenticated' "$work/extract-unlisted.log"
cmp "$work/input.enbu.executable" "$work/extracted.encl"
if "$work/enbu" extract "$work/input.enbu.extract" wrapped "$work/extracted.encl" > "$work/extract-needs-key.log" 2>&1; then exit 1; fi
grep -Fq 'no accepted signing key' "$work/extract-needs-key.log"
cmp "$work/input.enbu.executable" "$work/extracted.encl"
if "$work/enbu" extract "$work/input.enbu.tampered" main "$work/extracted.encl" --key "$work/input.enbu.pub" > "$work/extract-tampered.log" 2>&1; then exit 1; fi
grep -Fq 'digest mismatch for icon' "$work/extract-tampered.log"
cmp "$work/input.enbu.executable" "$work/extracted.encl"
if "$work/enbu" extract "$work/projected-compression.enbu" main "$work/extracted.encl" --key "$work/input.enbu.pub" > "$work/extract-needs-target.log" 2>&1; then exit 1; fi
grep -Fq 'missing required entry alternate' "$work/extract-needs-target.log"
"$work/enbu" extract "$work/projected-compression.enbu" main "$work/extracted.encl" \
	--target target demo-v1 --feature fast --key "$work/input.enbu.pub"
cmp "$work/input.enbu.executable" "$work/extracted.encl"
"$work/enbu" extract-variant "$work/input.enbu.compress-projection" tool "$work/selected.encl" \
	--key "$work/input.enbu.pub" --target target demo-v1 --feature fast
cmp "$work/input.enbu.executable" "$work/selected.encl"
if "$work/enbu" extract-variant "$work/input.enbu.compress-projection" tool "$work/selected.encl" \
	--key "$work/input.enbu.pub" --target target demo-v1 > "$work/extract-incompatible.log" 2>&1; then exit 1; fi
grep -Fq 'no authenticated compatible variant for tool' "$work/extract-incompatible.log"
if "$work/enbu" extract-variant "$work/input.enbu.exact" tool "$work/selected.encl" \
	--target target demo-v1 --feature fast > "$work/extract-unsigned.log" 2>&1; then exit 1; fi
grep -Fq 'variant extraction requires a verified SIGN or SEAL' "$work/extract-unsigned.log"
cmp "$work/input.enbu.executable" "$work/selected.encl"
"$compiler" build "$root/tests/enbu/freestanding/main.meh" --stdlib "$root/stdlib" \
	--target ennui/arm64 --runtime none --format pooka --entry mehfn.FindInBundle -o "$work/freestanding"
test -s "$work/freestanding.pook"
