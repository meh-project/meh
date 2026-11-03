#!/bin/bash
set -euo pipefail
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
if [[ $(uname -sm) != 'Darwin arm64' ]]; then
	echo 'native stack ABI fixture requires macOS ARM64' >&2
	exit 2
fi
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
clang=$(sh "$root/scripts/llvm-tool.sh" clang)
bound=$(command -v gtimeout || command -v timeout)
for platform in darwin linux; do
	# Isolate the actual helper so platform startup code need not be linked.
	# Both ARM64 instruction sequences run natively; VM commit is mocked.
	awk 'BEGIN { print ".text" }
		/^\.globl _?meh_(stack_grow_more|memmove_bytes)$/ { active=1 }
		active { print }
		active && /^[[:space:]]*ret$/ { active=0 }' \
		"$root/stdlib/runtime/asm/context_${platform}_arm64.s" > "$tmp/$platform.s"
done
"$bound" -k 2 60 "$clang" -O2 "$root/tests/security/native_stack/main.c" \
	"$root/tests/security/native_stack/check.s" "$tmp/darwin.s" "$tmp/linux.s" -o "$tmp/test"
"$bound" -k 2 10 "$tmp/test"
