#!/bin/sh
set -eu
ulimit -c 0
compiler=${1:?compiler path required}
stdlib=${2:?standard library path required}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d /tmp/meh-json-cycles-test.XXXXXX)
cleanup() {
	result=$?
	if [ "$result" = 0 ]; then rm -rf "$tmp"; else printf 'JSON cycle artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
mkdir "$tmp/unit"
cp "$root/tests/toolchain/jsonpkg.meh" "$tmp/unit/"
cp "$root/tests/toolchain/fixtures/json_cycles_unit.meh" "$tmp/unit/main.meh"
timeout_bin=$(command -v gtimeout || command -v timeout)
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"
for backend in '' llvm; do
	name=${backend:-native}
	if ! MEH_BACKEND=$backend MEH_CACHE_DIR="$tmp/cache" "$timeout_bin" -k 5 120 \
		"$compiler" build "$tmp/unit" --stdlib "$stdlib" --runtime full --static-runtime \
		--static-stdlib -o "$tmp/$name" > "$tmp/$name-build.log" 2>&1; then
		cat "$tmp/$name-build.log" >&2; exit 1
	fi
	for mode in normal deep; do
		set -- "$tmp/$name"
		if [ "$mode" = deep ]; then set -- "$@" deep; fi
		if ! MEH_LEAK=1 "$timeout_bin" -k 5 45 "$@" 2> "$tmp/$name-$mode.stderr"; then
			cat "$tmp/$name-$mode.stderr" >&2; exit 1
		fi
		if ! cmp "$tmp/expected.stderr" "$tmp/$name-$mode.stderr"; then
			cat "$tmp/$name-$mode.stderr" >&2; exit 1
		fi
	done
	printf '%s: sharing and deep graph controls report zero leaks\n' "$name"
	for mode in array object indirect-array indirect-object mixed; do
		status=0
		"$timeout_bin" -k 5 5 "$tmp/$name" "$mode" > "$tmp/rejected.log" 2>&1 || status=$?
		if [ "$status" != 1 ] || ! rg -q 'json: cannot marshal cyclic value' "$tmp/rejected.log"; then
			cat "$tmp/rejected.log" >&2
			printf 'Unexpected cycle rejection status: %s\n' "$status" >&2
			exit 1
		fi
	done
	printf '%s: 5 cycle rejection controls passed\n' "$name"
	rm "$tmp/$name"
done
