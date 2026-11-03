#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: big_domain_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
timeout=$(command -v gtimeout || command -v timeout)
tmp=$(mktemp -d /tmp/meh-big-domain.XXXXXX)
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Big domain artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
for backend in native llvm; do
	selection=; linker=--linker=mld
	if [ "$backend" = llvm ]; then selection=llvm; linker=; fi
	MEH_BACKEND="$selection" MEH_CACHE_DIR="$tmp/cache" "$timeout" -k 2 90 "$compiler" build "$root/tests/toolchain/big_domain.meh" \
		--stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib $linker --force -o "$tmp/check" \
		> "$tmp/$backend-build.log" 2>&1 || { cat "$tmp/$backend-build.log" >&2; exit 1; }
	while IFS='|' read -r mode expected; do
		status=0
		"$timeout" -k 2 10 "$tmp/check" "$mode" > "$tmp/output" 2>&1 || status=$?
		if [ "$status" != 1 ] || ! grep -qx "$expected" "$tmp/output"; then
			printf '%s %s: expected exit 1 and diagnostic, got %s\n' "$backend" "$mode" "$status" >&2
			cat "$tmp/output" >&2; exit 1
		fi
	done <<'CASES'
negative-exponent|big: negative modular exponent
zero-modulus|big: modulus must be positive
negative-modulus|big: modulus must be positive
montgomery-zero|big: Montgomery modulus must be positive and odd
montgomery-negative|big: Montgomery modulus must be positive and odd
montgomery-even|big: Montgomery modulus must be positive and odd
CASES
	done
printf 'Big invalid domains: both backends passed\n'
