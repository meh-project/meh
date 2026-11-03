#!/bin/sh
# Exercise the shared scanner directly, including native-backend nil checks.
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:-${MEH:-$root/mehc/mehc}}
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-function-type-parts.XXXXXX")
trap 'rm -rf "$work"' EXIT HUP INT TERM
cp "$root/tests/toolchain/fixtures/function_type_parts/main.meh" "$work/main.meh"
ruby - "$root/mehc/compiler/function_type_parts.meh" >> "$work/main.meh" <<'RUBY'
puts File.read(ARGV.fetch(0)).lines.reject { |line| line.start_with?('@mod ') }.join
RUBY
CC="$work/no-c-compiler" CXX="$work/no-cxx-compiler" MEH_CACHE_DIR="$work/cache" \
	"$compiler" build "$work/main.meh" --stdlib "$root/stdlib" --runtime full \
	--static-runtime --static-stdlib -o "$work/check" >"$work/build.log" 2>&1 \
	|| { cat "$work/build.log" >&2; exit 1; }
MEH_LEAK=1 perl -e 'alarm 5; exec @ARGV' "$work/check" >"$work/check.log" 2>&1 \
	|| { cat "$work/check.log" >&2; exit 1; }
cat "$work/check.log"
grep -q '^meh leak report: 0 object(s) never freed' "$work/check.log"
