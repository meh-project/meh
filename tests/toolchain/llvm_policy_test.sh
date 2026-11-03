#!/bin/sh
# Run against a freshly built compiler; bootstrap seeds build stage 2 first.
set -eu
export MEH_BACKEND=llvm
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
mehc=${1:?pass a freshly built compiler}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-llvm-policy.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
export  MEH_CACHE_DIR="$tmp/cache"
if ! "$mehc" script-lib --help >/dev/null 2>&1; then
	if ! MEH_CACHE_DIR="$tmp/seed-cache" "$mehc" build "$root/mehc" -o "$tmp/stage2" --force >"$tmp/seed.log" 2>&1; then
		cat "$tmp/seed.log" >&2
		exit 1
	fi
	mehc="$tmp/stage2"
fi
mkdir -p "$tmp/bin" "$tmp/prefix/bin" "$tmp/source"
printf 'println("LLVM policy ok")\n' > "$tmp/source/main.meh"
fail() { echo "llvm_policy_test: $*" >&2; cat "$tmp/log" >&2; exit 1; }
clang=$(sh "$root/scripts/llvm-tool.sh" clang)
cxx=$(sh "$root/scripts/llvm-tool.sh" clang++)
# Forbidden fallback executables fail visibly if any build path executes them.
for name in cc c++ gcc g++ ar nm llvm-nm strip ld lld; do
	printf '#!/bin/sh\necho forbidden >> "%s"\nexit 99\n' "$tmp/forbidden" > "$tmp/bin/$name"
	chmod 755 "$tmp/bin/$name"
done
export PATH="$tmp/bin:$PATH"
# An executable wrapper is accepted regardless of its filename or spaces.
printf 'clang version 23.1.0\n' > "$tmp/version"
printf '#!/bin/sh\nif [ "$1" = --version ]; then echo probe >> "%s"; cat "%s"; exit 0; fi\nexec "%s" "$@"\n' "$tmp/probes" "$tmp/version" "$cxx" > "$tmp/bin/Clang wrapper"
chmod 755 "$tmp/bin/Clang wrapper"
export CC="$clang" CXX='Clang wrapper'
"$mehc" build "$tmp/source/main.meh" -o "$tmp/app" --force >"$tmp/log" 2>&1 || fail 'initial build failed'
[ "$("$tmp/app")" = 'LLVM policy ok' ] || fail 'program output differs'
[ "$(wc -l < "$tmp/probes" | tr -d ' ')" = 1 ] || fail 'compiler version was probed repeatedly'
"$mehc" build "$tmp/source/main.meh" -o "$tmp/app" >"$tmp/log" 2>&1 || fail 'cached build failed'
grep -q 'up to date (cached)' "$tmp/log" || fail 'cache was not reused'
# Version changes at an unchanged wrapper path also invalidate the cache.
printf 'clang version 23.1.1\n' > "$tmp/version"
"$mehc" build "$tmp/source/main.meh" -o "$tmp/app" >"$tmp/log" 2>&1 || fail 'changed version build failed'
if grep -q 'up to date (cached)' "$tmp/log"; then fail 'changed version reused cache'; fi
# A changed tool path invalidates the same source/output cache entry.
CXX="$cxx" "$mehc" build "$tmp/source/main.meh" -o "$tmp/app" >"$tmp/log" 2>&1 || fail 'changed compiler build failed'
if grep -q 'up to date (cached)' "$tmp/log"; then fail 'changed compiler reused cache'; fi
printf '#!/bin/sh\necho "gcc version 15"\n' > "$tmp/bin/rejected"
chmod 755 "$tmp/bin/rejected"
for bad in "$tmp/bin/rejected" "$tmp/missing"; do
	if CXX="$bad" "$mehc" build "$tmp/source/main.meh" -o "$tmp/app" >"$tmp/log" 2>&1; then fail 'invalid CXX accepted cached output'; fi
	grep -q 'missing or rejected clang++' "$tmp/log" || fail 'missing compiler diagnostic'
done
if "$mehc" build "$tmp/source/main.meh" --linker="$tmp/bin/lld" -o "$tmp/app" >"$tmp/log" 2>&1; then fail 'generic lld accepted'; fi
[ ! -e "$tmp/forbidden" ] || fail 'forbidden tool executed'
# Source checking must remain independent of compiler overrides.
CXX="$tmp/missing" CC="$tmp/missing" "$mehc" check "$tmp/source/main.meh" >"$tmp/log" 2>&1 || fail 'source check required native tools'
CXX="$tmp/missing" CC="$tmp/missing" "$mehc" emit-ir "$tmp/source/main.meh" --target=wasm32-unknown-wasi -o "$tmp/source.wasm.ll" --force >"$tmp/log" 2>&1 || fail 'IR emission required native tools or a sysroot'
# A broken required tool in the selected prefix must fail before reuse.
printf '#!/bin/sh\necho LLVM\nexit 1\n' > "$tmp/prefix/bin/opt"
chmod 755 "$tmp/prefix/bin/opt"
if MEH_LLVM_PREFIX="$tmp/prefix" "$mehc" build "$tmp/source/main.meh" -o "$tmp/app" >"$tmp/log" 2>&1; then fail 'broken opt accepted'; fi
grep -q 'missing or rejected opt' "$tmp/log" || fail 'missing opt diagnostic'
"$mehc" doctor >"$tmp/log" 2>&1 || fail 'doctor failed'
grep -q 'ok: linker ' "$tmp/log" || fail 'doctor output lost when redirected'
[ ! -e "$tmp/forbidden" ] || fail 'forbidden tool executed'
echo 'llvm_policy_test: ok'
