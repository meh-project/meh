#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: arm64_data_format_test.sh COMPILER}
tmp=$(mktemp -d /tmp/meh-data-format.XXXXXX)
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Data formatting artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
. "$root/tests/object/source_groups.sh"
source_arm64_data_format=$(object_test_source "$root/tests/object/arm64_data_format.meh" "$tmp/source-arm64_data_format" "$root/tests/object/reloccheck")
run() {
	if ! "$@" > "$tmp/command.log" 2>&1; then
		printf 'failed command: %s\n' "$*" >&2
		cat "$tmp/command.log" >&2; exit 1
	fi
}
export MEH_CACHE_DIR="$tmp/cache"
mc=$(sh "$root/scripts/llvm-tool.sh" llvm-mc)
for backend in '' llvm; do
	run env MEH_BACKEND="$backend" "$compiler" build "$source_arm64_data_format" --stdlib "$root/stdlib" --static-runtime --static-stdlib --strip never -o "$tmp/test" --force
	MEH_DATA_FORMAT_OUTPUT="$tmp/generated" "$tmp/test"
	run /usr/bin/clang -target arm64-apple-macos11 -c "$tmp/generated.s" -o "$tmp/apple.o"
	run "$mc" -triple=aarch64-apple-macos11 -filetype=obj "$tmp/generated.s" -o "$tmp/llvm.o"
	for control in apple llvm; do
		MEH_DATA_FORMAT_OUTPUT="$tmp/generated" MEH_DATA_FORMAT_CONTROL="$tmp/$control.o" "$tmp/test"
	done
done
printf 'ARM64 data formatting: both backends and both assembler controls passed\n'
