#!/bin/bash
set -euo pipefail
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
[[ $(uname -s) == Darwin ]] || { echo 'fixture requires macOS' >&2; exit 2; }
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
clang=$(sh "$root/scripts/llvm-tool.sh" clang)
bound=$(command -v gtimeout || command -v timeout)
for cpu in arm64 x86_64; do
	for platform in darwin linux; do
		source="$root/stdlib/runtime/asm/context_${platform}_${cpu}.s"
		# Run the exact helper instructions without linking OS-specific startup.
		awk 'BEGIN { print ".text\n.globl _meh_relocate_context" }
			/^_?meh_relocate_context:$/ { active=1; print "_meh_relocate_context:"; next }
			active { print }
			active && /^[[:space:]]*retq?$/ { exit }' "$source" > "$tmp/helper.s"
		# Only the fixed register-count comparison may branch in the scalar loop.
		awk '/^_?meh_relocate_context:$/ { active=1 }
			active && /^3:$/ { exit bad }
			active && /^[[:space:]]*(b\.|cb|tb|j)/ {
				if ($0 !~ /^[[:space:]]*(b.ge|jae) 3f$/ && $0 !~ /^[[:space:]]*jmp 1b$/) bad=1
			}' "$tmp/helper.s" || { echo "scalar-dependent relocation branch: $platform/$cpu" >&2; exit 1; }
		defines=(-DTEST_LINUX_CONTEXT=0)
		[[ $platform != linux ]] || defines=(-DTEST_LINUX_CONTEXT=1)
		"$bound" -k 2 60 "$clang" -arch "$cpu" -O2 "${defines[@]}" \
			"$root/tests/security/native_relocation/main.c" "$tmp/helper.s" -o "$tmp/test"
		echo "$platform/$cpu instruction sequence:"
		"$bound" -k 2 10 arch "-$cpu" "$tmp/test"
	done
done
