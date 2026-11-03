#!/bin/sh
set -eu
ulimit -c 0
compiler=${1:?compiler path required}
stdlib=${2:?standard library path required}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d /tmp/meh-json-strings-test.XXXXXX)
cleanup() {
	result=$?
	if [ "$result" = 0 ]; then rm -rf "$tmp"; else printf 'JSON string artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
mkdir "$tmp/unit"
cp "$root/tests/toolchain/jsonpkg.meh" "$tmp/unit/"
cp "$root/tests/toolchain/fixtures/json_strings_unit.meh" "$tmp/unit/main.meh"
timeout_bin=$(command -v gtimeout || command -v timeout)
for backend in '' llvm; do
	name=${backend:-native}
	if ! MEH_BACKEND=$backend MEH_CACHE_DIR="$tmp/cache" "$timeout_bin" -k 5 120 \
		"$compiler" build "$tmp/unit" --stdlib "$stdlib" --runtime full --static-runtime \
		--static-stdlib -o "$tmp/$name" > "$tmp/$name-build.log" 2>&1; then
		cat "$tmp/$name-build.log" >&2; exit 1
	fi
	JSON_REFERENCE="$tmp/$name.json" "$timeout_bin" -k 5 15 "$tmp/$name"
	"$timeout_bin" -k 5 30 go run "$root/tests/toolchain/json_strings_reference.go" "$tmp/$name.json"
	for mode in string key; do
		for index in 0 1 2 3 4 5 6 7 8 9; do
			status=0
			"$timeout_bin" -k 5 5 "$tmp/$name" "$mode" "$index" > "$tmp/rejected.log" 2>&1 || status=$?
			if [ "$status" != 1 ] || ! rg -q 'json: cannot marshal invalid UTF-8' "$tmp/rejected.log"; then
				cat "$tmp/rejected.log" >&2
				printf 'Unexpected UTF-8 rejection status: %s\n' "$status" >&2
				exit 1
			fi
		done
	done
	printf '%s: 20 invalid UTF-8 rejection controls passed\n' "$name"
	rm "$tmp/$name"
done
