#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: native_default_test.sh COMPILER [MIXED_TARGET] [RUNNER]}
target=${2:-}
runner=${3:-}
work=$(mktemp -d "${TMPDIR:-/tmp/meh-build}/meh-native-default.XXXXXX")
trap 'rc=$?; if [ "$rc" = 0 ]; then rm -rf "$work"; else printf "Native default artefacts: %s\n" "$work" >&2; fi' EXIT
mkdir -p "$work/deny/bin" "$work/mixed"
cat > "$work/deny/bin/blocked" <<'SH'
#!/bin/sh
printf '%s\n' "${0##*/}" >> "$MEH_DENIED_TOOL_LOG"
exit 97
SH
chmod +x "$work/deny/bin/blocked"
for tool in opt llc llvm-as llvm-link; do ln -s blocked "$work/deny/bin/$tool"; done
export MEH_LLVM_PREFIX="$work/deny" MEH_DENIED_TOOL_LOG="$work/denied.log" MEH_CACHE_DIR="$work/cache"
unset MEH_BACKEND MEH_AMD64_CALLABLE_ABI CXX

cat > "$work/pure.meh" <<'MEH'
fn answer(n:int64) int64 { ret n + 2 }
fn main() int64 { ret answer(40) }
MEH
ln -s blocked "$work/deny/bin/ld.lld"
for cpu in amd64 arm64; do
	image="$work/pure-$cpu"
	CC="$work/deny/bin/blocked" PATH="$work/deny/bin" "$compiler" build "$work/pure.meh" \
		--stdlib "$root/stdlib" --target "linux/$cpu" --runtime none --strip never -o "$image"
	machine=62; if [ "$cpu" = arm64 ]; then machine=183; fi
	test "$(od -An -tu2 -j18 -N2 "$image" | tr -d '[:space:]')" = "$machine"
	test "$(od -An -tu2 -j56 -N2 "$image" | tr -d '[:space:]')" = 2
done
rm "$work/deny/bin/ld.lld"
test ! -s "$MEH_DENIED_TOOL_LOG"

if [ -z "$target" ]; then exit 0; fi
cat > "$work/mixed/main.meh" <<'MEH'
@impl c CValue "native.c"
@impl cpp CppValue "native.cpp"
extern fn CValue() int64
extern fn CppValue(n:int64) int64
fn main() int64 { ret CppValue(CValue()) }
MEH
cat > "$work/mixed/native.c" <<'C'
#include <stdint.h>
int64_t CValue(void) { return 39; }
C
cat > "$work/mixed/native.cpp" <<'CPP'
#include <cstdint>
#include <string>
extern "C" std::int64_t CppValue(std::int64_t n) { return std::stoll(std::to_string(n)) + 3; }
CPP
set -- --target "$target" --static-runtime --static-stdlib --strip always
if [ -n "${NATIVE_TEST_LINKER:-}" ]; then set -- "$@" --linker "$NATIVE_TEST_LINKER"; fi
if [ -n "${NATIVE_TEST_SYSROOT:-}" ]; then set -- "$@" --sysroot "$NATIVE_TEST_SYSROOT"; fi
"$compiler" build "$work/mixed/main.meh" --stdlib "$root/stdlib" "$@" -o "$work/mixed-programme"
rc=0
if [ -n "$runner" ]; then "$runner" "$work/mixed-programme" || rc=$?
elif [ "$target" = darwin/amd64 ]; then /usr/bin/arch -x86_64 "$work/mixed-programme" || rc=$?
else "$work/mixed-programme" || rc=$?
fi
test "$rc" = 42
test ! -s "$MEH_DENIED_TOOL_LOG"
printf 'Native default and mixed C/C++ through CC passed for %s\n' "$target"
