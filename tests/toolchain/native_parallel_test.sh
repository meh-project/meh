#!/bin/sh
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
MEH_BIN=${MEH:-$ROOT/mehc/mehc}
TMP=$(mktemp -d "${TMPDIR:-/tmp}/meh-native.XXXXXX")
trap 'rm -rf "$TMP"' EXIT

mkdir -p "$TMP/project"
cat >"$TMP/project/main.meh" <<'EOF'
extern fn alpha() int64
extern fn beta() int64
extern fn gamma() int64

fn main()
{
	println(alpha() + beta() + gamma())
}
EOF
cat >"$TMP/project/alpha.c" <<'EOF'
#include <stdint.h>
int64_t alpha(void) { return 10; }
EOF
cat >"$TMP/project/beta.c" <<'EOF'
#include <stdint.h>
int64_t beta(void) { return 20; }
EOF
cat >"$TMP/project/gamma.cpp" <<'EOF'
#include <cstdint>
extern "C" int64_t gamma(void) { return 30; }
EOF

export MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$ROOT/../meh-bootstrap}/v0/runtime/meh_runtime.cpp"
export MEH_CACHE_DIR="$TMP/cache"

"$MEH_BIN" build "$TMP/project/main.meh" -o "$TMP/project/out" --force
test "$("$TMP/project/out")" = 60

"$MEH_BIN" build "$TMP/project/main.meh" -o "$TMP/project/out" 2>&1 | grep -q 'up to date (cached)'
test -z "$(find "$TMP/project" -name '.meh_link*' -print -quit)"
test -n "$(find "$TMP/cache" -type f -print -quit)"

printf '%s\n' 'native parallel compilation and cache: ok'
