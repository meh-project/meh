#!/bin/sh
set -eu
compiler=${1:?usage: arm64_debug_line_test.sh COMPILER STDLIB}
stdlib=${2:?usage: arm64_debug_line_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-debug-line.XXXXXX")
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Debug line artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run() {
	if ! "$@" > "$tmp/command.log" 2>&1; then
		printf 'failed command: %s\n' "$*" >&2; cat "$tmp/command.log" >&2; exit 1
	fi
}
mkdir "$tmp/unit"
cp "$root/mehc/arm64_debug_line.meh" "$root/mehc/arm64_dwarf_leb.meh" "$root/tests/toolchain/fixtures/arm64_debug_line_unit.meh" "$tmp/unit/"
timeout=$(command -v gtimeout || command -v timeout)
mc=$(sh "$root/scripts/llvm-tool.sh" llvm-mc)
run go build -o "$tmp/check" "$root/tests/toolchain/dwarf_line_check.go"
ruby "$root/tests/toolchain/localise_compiler_fixture.rb" "$tmp/unit"
for backend in '' llvm; do
	run env MEH_BACKEND="$backend" MEH_CACHE_DIR="$tmp/cache" "$timeout" -k 5 180 "$compiler" build "$tmp/unit" \
		--stdlib "$stdlib" --static-runtime --static-stdlib --strip never -o "$tmp/test" --force
	MEH_DEBUG_LINE_OUTPUT="$tmp/generated" "$timeout" -k 5 30 "$tmp/test"
	for assembler in apple llvm; do
		for source in generated generated.first generated.second; do
			if [ "$assembler" = apple ]; then
				run /usr/bin/clang -target arm64-apple-macos11 -c "$tmp/$source.s" -o "$tmp/$source.o"
			else
				run "$mc" -triple=aarch64-apple-macos11 -dwarf-version=4 -filetype=obj "$tmp/$source.s" -o "$tmp/$source.o"
			fi
		done
		"$tmp/check" "$tmp/generated.o" "$tmp/generated.first.o" "$tmp/generated.second.o"
	done
done
printf 'ARM64 debug lines: native/LLVM producers match independently decoded Apple/LLVM source directives\n'
