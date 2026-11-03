#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: structured_dwarf_data_test.sh COMPILER [BASELINE]}
baseline=${2:-}
tmp=$(mktemp -d /tmp/meh-dwarf-data.XXXXXX)
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'DWARF data artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run() {
	if ! "$@" > "$tmp/command.log" 2>&1; then
		printf 'failed command: %s\n' "$*" >&2; cat "$tmp/command.log" >&2; exit 1
	fi
}
export MEH_CACHE_DIR="$tmp/cache"
work="$tmp/source with spaces Blå\"quote"
mkdir "$work"
cp "$root/tests/toolchain/fixtures/darwin_arm64_debug_info/main.meh" "$root/tests/toolchain/fixtures/darwin_arm64_debug_info/helpers.meh" "$work/"
run go build -o "$tmp/check" "$root/tests/toolchain/dwarf_data_check.go"
mc=$(sh "$root/scripts/llvm-tool.sh" llvm-mc)
build() {
	run env MEH_BACKEND= "$1" build "$work/main.meh" --stdlib "$root/stdlib" --static-runtime --static-stdlib --runtime full --debug-info --emit-asm --strip never -o "$tmp/$2" --force
	test "$("$tmp/$2")" = 7
	run /usr/bin/clang -target arm64-apple-macos11 -c "$tmp/$2.s" -o "$tmp/$2.apple.o"
	run "$mc" -triple=aarch64-apple-macos11 -filetype=obj "$tmp/$2.s" -o "$tmp/$2.llvm.o"
}
build "$compiler" candidate
for assembler in apple llvm; do "$tmp/check" "$tmp/candidate.$assembler.o"; done
"$tmp/check" "$tmp/candidate.apple.o" "$tmp/candidate.llvm.o"
if [ -n "$baseline" ]; then
	build "$baseline" baseline
	for assembler in apple llvm; do "$tmp/check" "$tmp/candidate.$assembler.o" "$tmp/baseline.$assembler.o"; done
fi
printf 'Structured DWARF: independent decoding, assembler controls and requested baseline comparison passed\n'
