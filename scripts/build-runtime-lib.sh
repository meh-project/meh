#!/bin/sh
# Builds the precompiled bootstrap C++ runtime library for legacy bootstrap/v0/FFI
# workflows. The self-hosted stage2 compiler does not link this runtime.
# would use and archived into $BUILD_DIR/runtime/<host>/libmeh_runtime.a,
# where <host> is the lowercased kernel and machine of the build host (e.g.
# darwin-arm64). Run from anywhere; paths resolve relative to this script.
# The runtime is embedded in the bootstrap compiler; this script writes only
# the optional development archive under $BUILD_DIR.
#
# Usage:
#   scripts/build-runtime-lib.sh                build (or reuse) the library
#   scripts/build-runtime-lib.sh -f            force a rebuild
#
# Environment: CXX (C++ compiler override), BUILD_DIR, MEH_LLVM_PREFIX.
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="${BUILD_DIR:-$ROOT/build}"

force=0
if [ "${1:-}" = "-f" ]; then
	force=1
fi

# The host directory name matches mehc's findRuntimeLib exactly:
# lower(uname -s)-<uname -m>, e.g. darwin-arm64.
host="$(uname -s | tr '[:upper:]' '[:lower:]')-$(uname -m)"
dir="$BUILD_DIR/runtime/$host"
lib="$dir/libmeh_runtime.a"

cxx=$(sh "$ROOT/scripts/llvm-tool.sh" clang++ "${CXX:-}")
ar_tool=$(sh "$ROOT/scripts/llvm-tool.sh" llvm-ar)
identity=$(printf '%s\n' "$cxx" "$ar_tool"; "$cxx" --version; "$ar_tool" --version; cat "${MEH_BOOTSTRAP_ROOT:-$ROOT/../meh-bootstrap}"/v0/runtime/meh_runtime*)
key=$(printf '%s' "$identity" | shasum -a 256)
if [ "$force" -eq 0 ] && [ -f "$lib" ] && [ -f "$lib.key" ] && [ "$(cat "$lib.key")" = "$key" ]; then
	echo "==> reusing $lib"
	exit 0
fi

mkdir -p "$dir"
echo "==> compiling the C++ runtime with $cxx"
# The exact non-debug flags from runtimeArgv in mehc/build.meh.
# shellcheck disable=SC2086
"$cxx" -c "${MEH_BOOTSTRAP_ROOT:-$ROOT/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" -o "$dir/meh_runtime.o" \
	-std=c++26 -O3 -fno-exceptions -fno-rtti -ffunction-sections -fdata-sections \
	-fno-asynchronous-unwind-tables -fno-omit-frame-pointer

echo "==> archiving with $ar_tool"
"$ar_tool" rcsD "$lib" "$dir/meh_runtime.o"
printf '%s\n' "$key" > "$lib.key"

rm -f "$dir/meh_runtime.o"
echo "wrote $lib"
