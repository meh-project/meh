#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: scalar_expression_analysis_test.sh COMPILER [STDLIB]}
stdlib=${2:-$root/stdlib}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-scalar-analysis.XXXXXX")
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Scalar analysis artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
# Compile the real compiler modules with a focused entry point. The analyser
# shares module-resolution and contract helpers with the compiler driver.
mkdir "$tmp/project"
: > "$tmp/mehkfile"
cp "$root"/mehc/*.meh "$tmp/project/"
cp -R "$root/mehc/compiler" "$root/mehc/script" "$root/mehc/asm" "$root/mehc/targetimage" "$tmp/project/"
for dir in amd64 arm64 build platform tooling; do cp -R "$root/mehc/$dir" "$tmp/project/"; done
cp "$root/tests/toolchain/fixtures/scalar_expression_analysis_unit.meh" "$tmp/project/main.meh"
if ! "$compiler" build "$tmp/project" --stdlib "$stdlib" --static-runtime --static-stdlib --force -o "$tmp/probe" > "$tmp/build.log" 2>&1; then
	cat "$tmp/build.log" >&2; exit 1
fi
"$tmp/probe" > "$tmp/stdout" 2> "$tmp/stderr"
printf 'scalar expression analysis: passed\n' > "$tmp/expected"
cmp "$tmp/expected" "$tmp/stdout"
[ ! -s "$tmp/stderr" ] || { cat "$tmp/stderr" >&2; exit 1; }
cat "$tmp/stdout"
