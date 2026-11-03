#!/usr/bin/env bash
set -euo pipefail
compiler=${1:?compiler path required}
stdlib=${2:?standard library path required}
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
. "$root/scripts/bench-lib.sh"
bench_require_root "$root"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-arm64-runtime-cache.XXXXXX")
cleanup() {
	status=$?
	if (( status == 0 )); then rm -rf "$tmp"; else printf 'runtime cache test artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
timeout_bin=$(command -v gtimeout || command -v timeout)
fixture="$MEH_BENCH_ROOT/darwin-arm64/performance/numeric_maps.meh"
: > "$tmp/previous.archives"
expected_count=0
for mode in stack neon; do
	MEH_BACKEND= MEH_ARM64_PIPELINE=$mode MEH_CACHE_DIR="$tmp/cache" \
		"$timeout_bin" -k 5 180 "$compiler" build "$fixture" --stdlib "$stdlib" \
		--runtime full --static-runtime --static-stdlib -O balanced -o "$tmp/$mode" --force \
		> "$tmp/$mode.log" 2>&1 || { cat "$tmp/$mode.log" >&2; exit 1; }
	"$timeout_bin" -k 5 20 "$tmp/$mode" > "$tmp/stdout" 2> "$tmp/stderr"
	cmp "$MEH_BENCH_ROOT/darwin-arm64/performance/numeric_maps.expected" "$tmp/stdout"
	[[ ! -s $tmp/stderr ]]
	find "$tmp/cache/runtime-static" -name libmeh_runtime.a -type f | sort > "$tmp/$mode.archives"
	count=$(wc -l < "$tmp/$mode.archives")
	expected_count=$((expected_count + 1))
	(( count == expected_count )) || { printf 'expected %s native runtime archives after %s, found %s\n' "$expected_count" "$mode" "$count" >&2; exit 1; }
	comm -13 "$tmp/previous.archives" "$tmp/$mode.archives" > "$tmp/$mode.new"
	(( $(wc -l < "$tmp/$mode.new") == 1 ))
	archive=$(cat "$tmp/$mode.new")
	shasum -a 256 "$archive" > "$tmp/$mode.sha256"
	cp "$tmp/$mode.archives" "$tmp/previous.archives"
done
# Native runtime generation honours the caller's pipeline. Switching back
# must reuse that pipeline's archive without replacing either configuration.
for mode in stack neon; do
	MEH_BACKEND= MEH_ARM64_PIPELINE=$mode MEH_CACHE_DIR="$tmp/cache" \
		"$timeout_bin" -k 5 180 "$compiler" build "$fixture" --stdlib "$stdlib" \
		--runtime full --static-runtime --static-stdlib -O balanced -o "$tmp/$mode" --force \
		> "$tmp/$mode-warm.log" 2>&1 || { cat "$tmp/$mode-warm.log" >&2; exit 1; }
	rg -q 'libmeh_runtime.a: up to date \(cached\)' "$tmp/$mode-warm.log"
	shasum -a 256 -c "$tmp/$mode.sha256" >/dev/null
done
# The caller must still reject invalid selectors before using a warm archive.
if MEH_BACKEND= MEH_ARM64_PIPELINE=invalid MEH_CACHE_DIR="$tmp/cache" \
	"$timeout_bin" -k 5 30 "$compiler" build "$fixture" --stdlib "$stdlib" \
	--runtime full --static-runtime --static-stdlib -o "$tmp/invalid" > "$tmp/invalid.log" 2>&1; then
	printf 'invalid pipeline reused a runtime cache entry\n' >&2; exit 1
fi
[[ ! -e $tmp/invalid ]]
rg -q 'unknown MEH_ARM64_PIPELINE' "$tmp/invalid.log"
if MEH_BACKEND=invalid MEH_CACHE_DIR="$tmp/cache" \
	"$timeout_bin" -k 5 30 "$compiler" build "$fixture" --stdlib "$stdlib" \
	--runtime full --static-runtime --static-stdlib -o "$tmp/invalid-backend" > "$tmp/invalid-backend.log" 2>&1; then
	printf 'invalid backend was hidden by a dependency build\n' >&2; exit 1
fi
[[ ! -e $tmp/invalid-backend ]]
rg -q 'unknown MEH_BACKEND' "$tmp/invalid-backend.log"
# Optimisation policy remains part of the native dependency identity.
MEH_BACKEND= MEH_ARM64_PIPELINE=neon MEH_CACHE_DIR="$tmp/cache" \
	"$timeout_bin" -k 5 180 "$compiler" build "$fixture" --stdlib "$stdlib" \
	--runtime full --static-runtime --static-stdlib -O none -o "$tmp/none" --force \
	> "$tmp/none.log" 2>&1 || { cat "$tmp/none.log" >&2; exit 1; }
"$timeout_bin" -k 5 20 "$tmp/none" > "$tmp/stdout" 2> "$tmp/stderr"
cmp "$MEH_BENCH_ROOT/darwin-arm64/performance/numeric_maps.expected" "$tmp/stdout"
[[ ! -s $tmp/stderr ]]
find "$tmp/cache/runtime-static" -name libmeh_runtime.a -type f > "$tmp/all.archives"
count=$(wc -l < "$tmp/all.archives")
(( count == 3 )) || { printf 'expected separate pipeline/optimisation runtime archives, found %s\n' "$count" >&2; exit 1; }
shasum -a 256 -c "$tmp/stack.sha256" >/dev/null
shasum -a 256 -c "$tmp/neon.sha256" >/dev/null
printf 'static runtime cache: native pipeline and optimisation identities, reuse and selector errors preserved\n'
