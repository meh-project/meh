#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: arm64_metadata_test.sh COMPILER}
tmp=$(mktemp -d /tmp/meh-metadata.XXXXXX)
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Metadata artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
. "$root/tests/object/source_groups.sh"
source_arm64_metadata=$(object_test_source "$root/tests/object/arm64_metadata.meh" "$tmp/source-arm64_metadata" "$root/tests/object/reloccheck")
run() {
	if ! "$@" > "$tmp/command.log" 2>&1; then
		printf 'failed command: %s\n' "$*" >&2; cat "$tmp/command.log" >&2; exit 1
	fi
}
export MEH_CACHE_DIR="$tmp/cache"
mc=$(sh "$root/scripts/llvm-tool.sh" llvm-mc)
lld=$(sh "$root/scripts/llvm-tool.sh" ld64.lld)
printf 'int seen; int main(void) { return seen == 42 ? 0 : 1; }\n' > "$tmp/main.c"
run /usr/bin/clang -c "$tmp/main.c" -o "$tmp/main.o"
for backend in '' llvm; do
	run env MEH_BACKEND="$backend" "$compiler" build "$source_arm64_metadata" --stdlib "$root/stdlib" --static-runtime --static-stdlib --strip never -o "$tmp/test" --force
	MEH_METADATA_OUTPUT="$tmp/generated" "$tmp/test"
	run /usr/bin/clang -target arm64-apple-macos11 -c "$tmp/generated.s" -o "$tmp/apple.o"
	run "$mc" -triple=aarch64-apple-macos11 -filetype=obj "$tmp/generated.s" -o "$tmp/llvm.o"
	for control in apple llvm; do
		MEH_METADATA_OUTPUT="$tmp/generated" MEH_METADATA_CONTROL="$tmp/$control.o" "$tmp/test"
	done
	for linker in apple lld; do
		for object in generated apple llvm; do
			if [ "$linker" = apple ]; then
				run /usr/bin/clang "$tmp/main.o" "$tmp/$object.o" -Wl,-dead_strip -o "$tmp/program"
			else
				run /usr/bin/clang -fuse-ld="$lld" "$tmp/main.o" "$tmp/$object.o" -Wl,-dead_strip -o "$tmp/program"
			fi
			"$tmp/program"
			/usr/bin/nm "$tmp/program" | grep -q _metadata_descriptor
		done
	done
done
printf 'ARM64 metadata: both backends/assemblers/linkers, constructors and dead-strip retention passed\n'
