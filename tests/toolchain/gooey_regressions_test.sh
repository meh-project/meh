#!/bin/sh
set -eu
compiler=${1:?compiler path required}
stdlib=${2:?stdlib path required}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-gooey-regressions.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
timeout=${MEH_TIMEOUT:-gtimeout}
for name in float_field_assignment deinit_method_call; do
	MEH_BACKEND=llvm MEH_CACHE_DIR="$tmp/$name-cache" "$timeout" -k 5 60 \
		"$compiler" build "$root/tests/lang/$name.meh" --stdlib "$stdlib" \
		-o "$tmp/$name" --force >"$tmp/build.log" 2>&1 || {
		cat "$tmp/build.log" >&2
		exit 1
	}
	"$timeout" -k 5 10 "$tmp/$name" >"$tmp/stdout" 2>"$tmp/stderr" || {
		cat "$tmp/stdout" "$tmp/stderr" >&2
		exit 1
	}
	printf '%s ok\n' "$(printf '%s' "$name" | tr '_' ' ')" >"$tmp/expected"
	cmp "$tmp/expected" "$tmp/stdout"
	[ ! -s "$tmp/stderr" ]
done
# Receiver protection must still let teardown reclaim the object and its fields.
MEH_BACKEND=llvm MEH_CACHE_DIR="$tmp/leak-cache" "$timeout" -k 5 60 \
	"$compiler" run --stdlib "$stdlib" --leakcheck \
	"$root/tests/lang/deinit_method_call.meh" -o "$tmp/deinit-leak" --force \
	>"$tmp/leak.log" 2>&1 || {
	cat "$tmp/leak.log" >&2
	exit 1
}
grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/leak.log" || {
	cat "$tmp/leak.log" >&2
	exit 1
}
echo "gooey_regressions_test: ok"
