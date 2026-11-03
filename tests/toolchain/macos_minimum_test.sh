#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: macos_minimum_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
tmp=$(mktemp -d /tmp/meh-macos-minimum.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'macOS minimum artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
export MEH_CACHE_DIR="$tmp/cache"
mkdir "$tmp/project"
cat > "$tmp/project/main.meh" <<'MEH'
fn main() int64 { ret 0 }
MEH
cat > "$tmp/project/mehkfile" <<'MEH'
@inc mehk
fn targets()
{
 p = mehk.Project("example.com/macos-minimum")
 b = p.Binary("probe")
 b.Source("main.meh")
 mehk.AddProject(p)
}
MEH
fail() { cat "$tmp/log" >&2; echo "macos_minimum_test: $*" >&2; exit 1; }
# Runtime assembly calls these synchronisation APIs directly. Ask Apple's
# availability annotations to check that they are present at the new minimum.
cat > "$tmp/availability.c" <<'C'
#include <os/os_sync_wait_on_address.h>
int check_runtime_apis(int *p) {
 return os_sync_wait_on_address(p, 0, 4, 0) +
        os_sync_wake_by_address_any(p, 4, 0) +
        os_sync_wake_by_address_all(p, 4, 0);
}
C
for arch in arm64 x86_64; do
	/usr/bin/clang -target "$arch-apple-macos15" -Werror=unguarded-availability -c "$tmp/availability.c" -o "$tmp/availability-$arch.o" > "$tmp/log" 2>&1 || fail "runtime APIs are unavailable for $arch at the minimum"
done
# Planning covers both architectures without requiring an Intel cross linker.
for target in darwin/arm64 darwin/x86_64; do
 case "$target" in darwin/arm64) triple=aarch64 ;; *) triple=x86_64 ;; esac
 "$compiler" plan --json "$tmp/project" --stdlib "$root/stdlib" --target "$target" > "$tmp/log" 2>&1 || fail 'default plan failed'
 grep -q "$triple-apple-macos15.0" "$tmp/log" || fail "wrong default target for $target"
 "$compiler" plan --json "$tmp/project" --stdlib "$root/stdlib" --target "$target" --macos-version 14.4 > "$tmp/log" 2>&1 || fail 'old-target plan failed'
 grep -q 'macos-version must be at least 15.0' "$tmp/log" || fail "old target was not rejected for $target"
done
"$compiler" plan --json "$tmp/project" --stdlib "$root/stdlib" --target linux/arm64 --sysroot / > "$tmp/log" 2>&1 || fail 'Linux plan failed'
grep -q 'aarch64-unknown-linux-gnu' "$tmp/log" || fail 'macOS minimum changed the Linux target'
for linker in apple mld; do
 set --
 if [ "$linker" = mld ]; then set -- --linker mld; fi
 "$compiler" build "$tmp/project/main.meh" --stdlib "$root/stdlib" --runtime none "$@" -o "$tmp/$linker" > "$tmp/log" 2>&1 || fail "$linker default build failed"
 /usr/bin/otool -l "$tmp/$linker" > "$tmp/load"
 grep -A 4 'cmd LC_BUILD_VERSION' "$tmp/load" | grep -q 'minos 15.0' || fail "$linker output has the wrong minimum"
 "$tmp/$linker" || fail "$linker output did not run"
done
# Intel still uses the LLVM path; inspect its cross-built image without
# requiring Rosetta or an Intel machine to execute it.
"$compiler" build "$tmp/project/main.meh" --stdlib "$root/stdlib" --target darwin/x86_64 --runtime none --static-runtime --static-stdlib --strip never --sysroot "$(/usr/bin/xcrun --sdk macosx --show-sdk-path)" -o "$tmp/intel" > "$tmp/log" 2>&1 || fail 'Intel cross build failed'
/usr/bin/otool -l "$tmp/intel" > "$tmp/load"
grep -A 4 'cmd LC_BUILD_VERSION' "$tmp/load" | grep -q 'minos 15.0' || fail 'Intel output has the wrong minimum'
if "$compiler" build "$tmp/project/main.meh" --stdlib "$root/stdlib" --runtime none --macos-version 14.4 -o "$tmp/old" > "$tmp/log" 2>&1; then fail 'old deployment build succeeded'; fi
grep -q 'macos-version must be at least 15.0' "$tmp/log" || fail 'old deployment failed for an unrelated reason'
# A newer explicit target remains selectable; the image need not run on a 15 host.
"$compiler" build "$tmp/project/main.meh" --stdlib "$root/stdlib" --runtime none --macos-version 16.0 -o "$tmp/newer" > "$tmp/log" 2>&1 || fail 'newer deployment build failed'
/usr/bin/otool -l "$tmp/newer" > "$tmp/load"
grep -A 4 'cmd LC_BUILD_VERSION' "$tmp/load" | grep -q 'minos 16.0' || fail 'newer output has the wrong minimum'
# A compatible compiler may have an obsolete SDK baked into its configuration.
# The compiler must pass the selected SDK explicitly, including to wrappers.
mkdir "$tmp/foreign"
cat > "$tmp/foreign/main.meh" <<'MEH'
@impl c nativeValue "native.c"
extern fn nativeValue() int64
fn main() int64 { ret nativeValue() - 7 }
MEH
cat > "$tmp/foreign/native.c" <<'C'
#include <errno.h>
long long nativeValue(void) { return 7; }
C
cat > "$tmp/clang wrapper" <<'SH'
#!/bin/sh
exec /usr/bin/clang -isysroot "$MEH_BAD_SDK" "$@"
SH
chmod +x "$tmp/clang wrapper"
export MEH_BAD_SDK="$tmp/missing-sdk"
sdk=$(/usr/bin/xcrun --sdk macosx --show-sdk-path)
mkdir "$tmp/SDK with spaces"
ln -s "$sdk/usr" "$tmp/SDK with spaces/usr"
ln -s "$sdk/System" "$tmp/SDK with spaces/System"
cp "$sdk/SDKSettings.json" "$tmp/SDK with spaces/SDKSettings.json"
for selection in default explicit; do
	set --
	if [ "$selection" = explicit ]; then set -- --sysroot "$tmp/SDK with spaces"; fi
	"$compiler" build "$tmp/foreign/main.meh" --stdlib "$root/stdlib" --runtime none --cc "$tmp/clang wrapper" "$@" -o "$tmp/foreign-$selection" > "$tmp/log" 2>&1 || fail "$selection SDK was not passed to the selected C compiler"
	"$tmp/foreign-$selection" || fail "$selection SDK foreign-source executable failed"
done
mkdir "$tmp/foreign-cpp"
cat > "$tmp/foreign-cpp/main.meh" <<'MEH'
@impl cpp nativeValue "native.cpp"
extern fn nativeValue() int64
fn main() int64 { ret nativeValue() - 7 }
MEH
cat > "$tmp/foreign-cpp/native.cpp" <<'CPP'
#include <cerrno>
extern "C" long long nativeValue(void) { return 7; }
CPP
cat > "$tmp/clang++ wrapper" <<'SH'
#!/bin/sh
exec /usr/bin/clang++ -isysroot "$MEH_BAD_SDK" "$@"
SH
chmod +x "$tmp/clang++ wrapper"
"$compiler" build "$tmp/foreign-cpp/main.meh" --stdlib "$root/stdlib" --runtime none --cxx "$tmp/clang++ wrapper" --sysroot "$tmp/SDK with spaces" -o "$tmp/foreign-cpp-app" > "$tmp/log" 2>&1 || fail 'selected C++ compiler did not receive the SDK'
"$tmp/foreign-cpp-app" || fail 'C++ foreign-source executable failed'
printf 'macOS minimum: ARM64 and Intel plans, linker outputs and version rejection passed\n'
