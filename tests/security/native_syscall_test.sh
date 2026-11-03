#!/bin/bash
set -euo pipefail
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
cpu=${1:?usage: native_syscall_test.sh arm64|x86_64}
[[ $(uname -s) == Darwin && ( "$cpu" == arm64 || "$cpu" == x86_64 ) ]] || exit 2
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
clang=$(sh "$root/scripts/llvm-tool.sh" clang)
bound=$(command -v gtimeout || command -v timeout)
"$bound" -k 2 60 "$clang" -arch "$cpu" -O2 "$root/tests/security/native_syscall/main.c" \
	"$root/stdlib/runtime/asm/syscall_darwin_${cpu}.s" -o "$tmp/test"
"$bound" -k 2 10 /usr/bin/arch "-$cpu" "$tmp/test"
