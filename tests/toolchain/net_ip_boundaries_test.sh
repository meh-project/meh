#!/bin/sh
set -eu
compiler=${1:?compiler path required}
stdlib=${2:?standard library path required}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d /tmp/meh-ip-boundaries-test.XXXXXX)
cleanup() {
	result=$?
	if [ "$result" = 0 ]; then rm -rf "$tmp"; else printf 'IP boundary artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
mkdir "$tmp/unit"
cp "$root/tests/toolchain/net_ippkg.meh" "$tmp/unit/"
cp "$root/tests/toolchain/fixtures/net_ip_boundaries_unit.meh" "$tmp/unit/main.meh"
timeout_bin=$(command -v gtimeout || command -v timeout)
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"
for backend in '' llvm; do
	name=${backend:-native}
	if ! MEH_BACKEND=$backend MEH_CACHE_DIR="$tmp/cache" "$timeout_bin" -k 5 120 \
		"$compiler" build "$tmp/unit" --stdlib "$stdlib" --runtime full --static-runtime \
		--static-stdlib -o "$tmp/$name" > "$tmp/$name-build.log" 2>&1; then
		cat "$tmp/$name-build.log" >&2; exit 1
	fi
	if ! IP_REFERENCE="$tmp/$name.tsv" MEH_LEAK=1 "$timeout_bin" -k 5 25 "$tmp/$name" 2> "$tmp/$name.stderr"; then
		cat "$tmp/$name.stderr" >&2; exit 1
	fi
	if ! cmp "$tmp/expected.stderr" "$tmp/$name.stderr"; then
		cat "$tmp/$name.stderr" >&2; exit 1
	fi
	"$timeout_bin" -k 5 30 go run "$root/tests/toolchain/net_ip_reference.go" "$tmp/$name.tsv"
	printf '%s: pure IP boundary controls report zero leaks\n' "$name"
	rm "$tmp/$name"
done
