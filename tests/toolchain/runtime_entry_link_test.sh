#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
mehc=${MEHC:-$root/mehc/mehc}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-runtime-entry.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

# Full runtime links context assembly whose entry adapters call runtimeStartup
# and coroRuntimeMain outside LLVM's visible call graph. Automatic runtime may
# discard that object when the program has no coroutine or native dependency.
cat >"$tmp/main.meh" <<'MEH'
fn main() { println("runtime entry ok") }
MEH

if [ "$#" -eq 0 ]; then set -- host; fi
for target in "$@"; do
	for mode in auto full; do
		if [ "$target" = host ]; then
			MEH_CACHE_DIR="$tmp/cache" "$mehc" build "$tmp/main.meh" --runtime "$mode" \
				-o "$tmp/program" --force >"$tmp/build.log" 2>&1 || {
				cat "$tmp/build.log" >&2; exit 1;
			}
			"$tmp/program" >"$tmp/output" 2>"$tmp/errors"
			if [ "$(cat "$tmp/output")" != 'runtime entry ok' ] || [ -s "$tmp/errors" ]; then
				cat "$tmp/output" "$tmp/errors" >&2; exit 1
			fi
		else
			MEH_CACHE_DIR="$tmp/cache" "$mehc" build "$tmp/main.meh" -T "$target" --runtime "$mode" \
				-o "$tmp/program" --force >"$tmp/build.log" 2>&1 || {
				cat "$tmp/build.log" >&2; exit 1;
			}
		fi
		printf 'runtime entry link: %s %s ok\n' "$target" "$mode"
	done
done
