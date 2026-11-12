#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:-$root/mehc/mehc}
backends=${2:-'native llvm'}
# These are independent validation tools, explicitly selected by the caller.
# They are not production compiler discovery policy.
clang=${AMD64_TEST_CLANG:-/usr/bin/clang}
mc=${AMD64_TEST_LLVM_MC:?Set AMD64_TEST_LLVM_MC to an independent llvm-mc executable}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-amd64-families.XXXXXX")
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'amd64 test artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
export MEH_CACHE_DIR="$tmp/cache"
"$compiler" version
"$clang" --version | head -1
"$mc" --version | head -1
"$clang" -target x86_64-apple-macos15 -mrelax-all -c "$root/tests/amd64/wide_immediates.s" -o "$tmp/wide-apple.o"
"$mc" -triple=x86_64-apple-macos15 -mc-relax-all -filetype=obj "$root/tests/amd64/wide_immediates.s" -o "$tmp/wide-llvm.o"
"$clang" -target x86_64-apple-macos15 -c "$root/tests/amd64/wide_shifts.s" -o "$tmp/shifts-apple.o"
"$mc" -triple=x86_64-apple-macos15 -filetype=obj "$root/tests/amd64/wide_shifts.s" -o "$tmp/shifts-llvm.o"
for backend in $backends; do
	if [ "$backend" = native ]; then backend=''; fi
	if ! MEH_BACKEND="$backend" "$compiler" build "$root/tests/amd64/families.meh" --stdlib "$root/stdlib" --static-runtime --static-stdlib --strip never -o "$tmp/test" --force > "$tmp/build.log" 2>&1; then
		cat "$tmp/build.log" >&2
		exit 1
	fi
	MEH_AMD64_ASSEMBLY="$tmp/instructions.s" "$tmp/test"
	"$clang" -target x86_64-apple-macos15 -c "$tmp/instructions.s" -o "$tmp/apple.o"
	MEH_AMD64_OBJECT="$tmp/apple.o" MEH_AMD64_WIDE_OBJECT="$tmp/wide-apple.o" MEH_AMD64_WIDE_SHIFTS="$tmp/shifts-apple.o" "$tmp/test"
	"$mc" -triple=x86_64-apple-macos15 -filetype=obj "$tmp/instructions.s" -o "$tmp/llvm.o"
	MEH_AMD64_OBJECT="$tmp/llvm.o" MEH_AMD64_WIDE_OBJECT="$tmp/wide-llvm.o" MEH_AMD64_WIDE_SHIFTS="$tmp/shifts-llvm.o" "$tmp/test"
done
