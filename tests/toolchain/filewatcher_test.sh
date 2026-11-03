#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:-$root/mehc/mehc}
tmpd=$(mktemp -d "${TMPDIR:-/tmp}/meh-filewatcher.XXXXXX")
trap 'rm -rf "$tmpd"' EXIT HUP INT TERM
export CC="$tmpd/no-c-compiler" CXX="$tmpd/no-cxx-compiler"
set --
if [ -n "${MEH_FILEWATCHER_TARGET:-}" ]; then set -- --target "$MEH_FILEWATCHER_TARGET"; fi

MEH_CACHE_DIR="$tmpd/cache" "$compiler" build --stdlib "$root/stdlib" \
	"$root/tests/toolchain/filewatcher_integration.meh" -o "$tmpd/filewatcher" --force \
	--runtime full --static-runtime --static-stdlib "$@" \
	>"$tmpd/build.log" 2>&1 || {
	cat "$tmpd/build.log" >&2
	exit 1
}

perl -e 'alarm 10; exec @ARGV' "$tmpd/filewatcher"

# Repeated timeouts must release all temporary state and returned values.
# --leakcheck is a run flag, so this part needs the self-hosted compiler.
if [ "$(basename "$(dirname "$compiler")")" != "v0" ]; then
	(
		cd "$tmpd"
		MEH_CACHE_DIR="$tmpd/leak-cache" "$compiler" run --stdlib "$root/stdlib" --leakcheck \
			"$root/tests/toolchain/filewatcher_timeout.meh" -o "$tmpd/filewatcher-leak" --force \
			--runtime full --static-runtime --static-stdlib "$@"
	) >"$tmpd/leak.log" 2>&1 || {
		cat "$tmpd/leak.log" >&2
		exit 1
	}
	grep -q '^meh leak report: 0 object(s) never freed' "$tmpd/leak.log" || {
		cat "$tmpd/leak.log" >&2
		echo "filewatcher: timeout poll leaked" >&2
		exit 1
	}
fi
