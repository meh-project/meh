#!/bin/sh
set -eu
compiler=${1:?compiler path required}
stdlib=${2:?standard library path required}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d /tmp/meh-json-numbers-test.XXXXXX)
cleanup() {
	result=$?
	if [ "$result" = 0 ]; then rm -rf "$tmp"; else printf 'JSON number artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
mkdir "$tmp/unit"
cp "$root/tests/toolchain/jsonpkg.meh" "$tmp/unit/"
cp "$root/tests/toolchain/fixtures/json_numbers_unit.meh" "$tmp/unit/main.meh"
timeout_bin=$(command -v gtimeout || command -v timeout)
for backend in '' llvm; do
	name=${backend:-native}
	if ! MEH_BACKEND=$backend MEH_CACHE_DIR="$tmp/cache" "$timeout_bin" -k 5 120 \
		"$compiler" build "$tmp/unit" --stdlib "$stdlib" --runtime full --static-runtime \
		--static-stdlib -o "$tmp/$name" > "$tmp/$name-build.log" 2>&1; then
		cat "$tmp/$name-build.log" >&2; exit 1
	fi
	JSON_REFERENCE="$tmp/$name.tsv" "$timeout_bin" -k 5 45 "$tmp/$name"
	"$timeout_bin" -k 5 30 go run "$root/tests/toolchain/json_numbers_reference.go" "$tmp/$name.tsv"
	for mode in positive negative nan; do
		status=0
		"$timeout_bin" -k 5 10 "$tmp/$name" "$mode" > "$tmp/rejected.log" 2>&1 || status=$?
		if [ "$status" != 1 ] || ! rg -q 'json: cannot marshal non-finite number' "$tmp/rejected.log"; then
			cat "$tmp/rejected.log" >&2
			printf 'Unexpected non-finite rejection status: %s\n' "$status" >&2
			exit 1
		fi
	done
	rm "$tmp/$name"
done
