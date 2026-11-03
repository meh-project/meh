#!/bin/sh
set -eu

compiler=$1
stdlib_root=$2
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-module-cycle.XXXXXX")
trap 'rm -rf "$tmp"' EXIT INT TERM

mkdir -p "$tmp/cycle_a" "$tmp/cycle_b"
touch "$tmp/mehkfile"
printf '%s\n' '@inc cycle_a' 'fn main() {}' > "$tmp/main.meh"
printf '%s\n' '@inc cycle_b' 'fn cycleA() {}' > "$tmp/cycle_a/a.meh"
mkdir -p "$tmp/cycle_a" "$tmp/cycle_b"
touch "$tmp/mehkfile"
printf '%s\n' '@inc cycle_a' 'fn cycleB() {}' > "$tmp/cycle_b/b.meh"

"$compiler" check --stdlib "$stdlib_root" "$tmp/main.meh"
