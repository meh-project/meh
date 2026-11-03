#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
compiler=${MEH:-$root/mehc/mehc}

"$compiler" build "$root/tests/toolchain/readline_pipe.meh" -o "$tmp/readline-pipe" --force >/dev/null
output=$(printf '\na\000b\nfinal' | "$tmp/readline-pipe")
[ "$output" = "readline pipe ok" ]
