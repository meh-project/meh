#!/bin/sh
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
SEED=${MEH_STAGE1:-${MEH_BOOTSTRAP_ROOT:-$ROOT/../meh-bootstrap}/mehc}
TMP=$(mktemp -d "${TMPDIR:-/tmp}/meh-bootstrap-stdlib.XXXXXX")
TMP=$(CDPATH= cd -- "$TMP" && pwd -P)
trap 'rm -rf "$TMP"' EXIT HUP INT TERM

fail()
{
	echo "bootstrap_stdlib_precedence_test: $*" >&2
	exit 1
}

[ -x "$SEED" ] || fail "stage1 compiler not found: $SEED"
. "$ROOT/scripts/bootstrap-lib.sh"
case "$SEED" in /*) ;; *) SEED="$PWD/$SEED" ;; esac

mkdir -p "$TMP/repo"
cp -R "$ROOT/mehc" "$TMP/repo/mehc"
cp -R "$ROOT/tools" "$TMP/repo/tools"
cp -R "$ROOT/docs" "$TMP/repo/docs"
cp "$ROOT/README.md" "$TMP/repo/README.md"
cp "$ROOT/mehkfile" "$TMP/repo/mehkfile"
ln -s "$ROOT/stdlib" "$TMP/repo/stdlib"
ln -s "${MEH_BOOTSTRAP_ROOT:-$ROOT/../meh-bootstrap}" "$TMP/meh-bootstrap"
ln -s "$ROOT/scripts" "$TMP/repo/scripts"

# The source tree may contain an ignored compiler from an earlier checkout
# build. Do not let that artefact satisfy this test before stage 1 has built
# the fixture's compiler.
rm -f "$TMP/repo/mehc/mehc" "$TMP/repo/tools/mehshape/mehshape" \
	"$TMP/repo/tools/meh-tools/meh-tools" \
	"$TMP/repo/mehc/libmeh_runtime.dylib" "$TMP/repo/mehc/libmeh_std.dylib" \
	"$TMP/repo/mehc/libmeh_runtime.so" "$TMP/repo/mehc/libmeh_std.so"

# The bootstrap must use the explicitly selected repository standard library
# while it starts building the self-hosted compiler.
MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$ROOT/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
MEH_CACHE_DIR="$TMP/cache" \
	meh_build_seed_compiler "$SEED" "$TMP/repo" "$TMP" "$TMP/repo/mehc/mehc" --force >"$TMP/output" 2>&1 || {
	cat "$TMP/output" >&2
	fail "stage1 build failed with a stale stdlib"
}

stage2="$TMP/repo/mehc/mehc"
[ -x "$stage2" ] || fail "stage1 did not produce the checkout compiler"

MEHK_BOOTSTRAP_HANDOFF=1 \
MEH_CACHE_DIR="$TMP/cache-stage2" \
	"$stage2" install "$TMP/repo" --stdlib "$ROOT/stdlib" --prefix "$TMP/prefix" >>"$TMP/output" 2>&1 || {
	cat "$TMP/output" >&2
	fail "stage2 install failed after bootstrap"
}

[ -x "$TMP/prefix/bin/mehc" ] || fail "stage2 compiler was not installed"
[ "$("$stage2" version)" = "$("$TMP/prefix/bin/mehc" version)" ] || fail "installed compiler differs from checkout compiler"
cmp -s "$stage2" "$TMP/prefix/bin/mehc" || fail "installed compiler differs from rebuilt stage2"
case "$(uname -s)" in
Darwin)
	[ -f "$TMP/prefix/lib/libmeh_runtime.dylib" ] && [ -f "$TMP/prefix/lib/libmeh_std.dylib" ] || fail "shared Meh libraries were not installed"
	otool -L "$TMP/prefix/bin/mehc" | grep -q 'libmeh_runtime.dylib' || fail "installed compiler embeds the runtime"
	otool -L "$TMP/prefix/bin/mehc" | grep -q 'libmeh_std.dylib' || fail "installed compiler embeds the standard library"
	;;
Linux)
	[ -f "$TMP/prefix/lib/libmeh_runtime.so" ] && [ -f "$TMP/prefix/lib/libmeh_std.so" ] || fail "shared Meh libraries were not installed"
	readelf -d "$TMP/prefix/bin/mehc" | grep -q 'libmeh_runtime.so' || fail "installed compiler embeds the runtime"
	readelf -d "$TMP/prefix/bin/mehc" | grep -q 'libmeh_std.so' || fail "installed compiler embeds the standard library"
	;;
esac
[ -f "$TMP/prefix/stdlib/os/manifest.json" ] || fail "installed stdlib module manifest is missing"
grep -Fq '"name": "grimdork.net/stdlib/os"' "$TMP/prefix/stdlib/os/manifest.json" || fail "installed stdlib module name is incorrect"
"$TMP/prefix/bin/mehc" version >/dev/null 2>&1 || fail "installed stage2 compiler is not runnable"

if find "$TMP/prefix" -type f \( \
	-name 'meh_runtime.cpp' -o \
	-name 'meh_runtime_*.inc' -o \
	-name 'meh_runtime_*.h' -o \
	-name 'libmeh_runtime.a' \
\) | grep -q .; then
	fail "stage2 install still contains transitional C++ runtime assets"
fi

# Stage 1's bootstrap image embeds Meh libraries. The handoff must rebuild
# it with shared libraries before installation.
grep -q 'libmeh_runtime' "$TMP/output" || fail "handoff did not build the shared runtime"

echo "bootstrap_stdlib_precedence_test: ok"
