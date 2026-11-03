#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?compiler path required}
tmp=$(mktemp -d /tmp/meh-union-parity.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Union parity artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
ulimit -c 0
bound=$(command -v gtimeout || command -v timeout)
export MEH_CACHE_DIR="$tmp/cache"
for fixture in union_values record_values closed_channel_defaults; do
	source="$root/tests/script/$fixture.meh"
	expected='union value parity passed'
	if [ "$fixture" = record_values ]; then expected='record value parity passed'; fi
	if [ "$fixture" = closed_channel_defaults ]; then
		source="$root/tests/lang/closed_channel_defaults.meh"
		expected='closed channel defaults passed'
	fi
	printf '%s\n' "$expected" > "$tmp/expected"
	for backend in '' llvm; do
		if ! MEH_BACKEND="$backend" "$bound" -k 5 300 "$compiler" build "$source" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib --force -o "$tmp/check" > "$tmp/build.log" 2>&1; then cat "$tmp/build.log" >&2; exit 1; fi
		if ! MEH_LEAK=1 MEHPROCS=1 "$bound" -k 2 30 "$tmp/check" > "$tmp/out" 2> "$tmp/err"; then cat "$tmp/out" "$tmp/err" >&2; exit 1; fi
		cmp "$tmp/expected" "$tmp/out"
		printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' | cmp - "$tmp/err"
		printf '%s: %s passed\n' "$fixture" "${backend:-native}"
	done
	if [ "$fixture" = closed_channel_defaults ]; then continue; fi
	"$bound" -k 2 30 "$compiler" script --stdlib "$root/stdlib" "$source" > "$tmp/out" 2> "$tmp/err" || { cat "$tmp/out" "$tmp/err" >&2; exit 1; }
	cmp "$tmp/expected" "$tmp/out"
	test ! -s "$tmp/err"
	printf '%s: script passed\n' "$fixture"
done
# Returning from main and explicitly exiting have the same process-status
# contract as compiled programmes; deferred exit takes precedence over return.
for value in -1 0 7 257; do
	expected=$(( (value % 256 + 256) % 256 ))
	printf 'fn main() int64 { ret %s }\n' "$value" > "$tmp/status.meh"
	status=0
	"$bound" -k 2 30 "$compiler" script --stdlib "$root/stdlib" "$tmp/status.meh" > "$tmp/out" 2> "$tmp/err" || status=$?
	test "$status" = "$expected"
	test ! -s "$tmp/out"; test ! -s "$tmp/err"
done
printf 'fn main() int64 { defer { exit(5) }; ret 7 }\n' > "$tmp/status.meh"
status=0
"$bound" -k 2 30 "$compiler" script --stdlib "$root/stdlib" "$tmp/status.meh" > "$tmp/out" 2> "$tmp/err" || status=$?
test "$status" = 5
test ! -s "$tmp/out"; test ! -s "$tmp/err"
printf 'Script value and exit-status parity passed\n'
printf 'variant Choice { Value(number:int64); Empty }\nfn main() {}\n' > "$tmp/variant.meh"
if "$compiler" script --stdlib "$root/stdlib" "$tmp/variant.meh" > "$tmp/out" 2> "$tmp/err"; then
	printf 'Unsupported script variant was accepted\n' >&2
	exit 1
fi
rg -q 'variants are unavailable in script mode' "$tmp/err"
