#!/bin/sh
set -eu
compiler=${1:?compiler path required}
stdlib=${2:?standard library path required}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d /tmp/meh-rand-boundaries-test.XXXXXX)
cleanup() {
	result=$?
	if [ "$result" = 0 ]; then rm -rf "$tmp"; else printf 'Rand boundary artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
mkdir "$tmp/unit"
cp "$root/tests/toolchain/randpkg.meh" "$tmp/unit/"
cp "$root/tests/toolchain/fixtures/rand_boundaries_unit.meh" "$tmp/unit/main.meh"
# Exercise the production rejection loop with a finite deterministic entropy
# sequence; exhaustion fails immediately instead of treating a timeout as success.
sed -n '/^fn Intn(/,/^}/p' "$stdlib/math/rand/rand.meh" | \
	sed 's/fn Intn(n:int64)/fn sampledIntn(n:int64, source:Entropy)/; s/Uint64()/source.Next()/' > "$tmp/unit/sampled.meh"
timeout_bin=$(command -v gtimeout || command -v timeout)
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"
for backend in '' llvm; do
	name=${backend:-native}
	if ! MEH_BACKEND=$backend MEH_CACHE_DIR="$tmp/cache" "$timeout_bin" -k 5 120 \
		"$compiler" build "$tmp/unit" --stdlib "$stdlib" --runtime full --static-runtime \
		--static-stdlib -o "$tmp/$name" > "$tmp/$name-build.log" 2>&1; then
		cat "$tmp/$name-build.log" >&2; exit 1
	fi
	if ! MEH_LEAK=1 "$timeout_bin" -k 5 20 "$tmp/$name" 2> "$tmp/$name.stderr"; then
		cat "$tmp/$name.stderr" >&2; exit 1
	fi
	if ! cmp "$tmp/expected.stderr" "$tmp/$name.stderr"; then
		cat "$tmp/$name.stderr" >&2; exit 1
	fi
	printf '%s: deterministic rejection and CSPRNG smoke report zero leaks\n' "$name"
	rm "$tmp/$name"
done
