#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: darwin_native_driver_cache_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
work=$(mktemp -d /tmp/meh-native-driver-cache.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$work"; else printf 'Native driver cache artefacts: %s\n' "$work" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
limit=$(command -v gtimeout || command -v timeout)
cc=$(sh "$root/scripts/llvm-tool.sh" clang)
plugin="$(CDPATH= cd -- "$(dirname "$cc")/../lib" && pwd -P)/libLTO.dylib"
test -f "$plugin"
export MEH_BACKEND=llvm MEH_CACHE_DIR="$work/cache"
mkdir "$work/source"
cat > "$work/source/main.meh" <<'MEH'
extern fn fixtureValue() int64
fn main() int64 { ret fixtureValue() }
MEH
cat > "$work/source/mehkfile" <<MEH
@inc mehk
fn targets()
{
	p = mehk.Project("local/native-driver-cache")
	b = p.Binary("app")
	b.Source("main.meh")
	b.LinkFlags("release", "$work/provider.o")
	b.LinkFlags("explicit", "$work/provider.o -Wl,-lto_library,$plugin")
	mehk.AddProject(p)
}
MEH
fail() { cat "$work/build.log" >&2; echo "$*" >&2; exit 1; }
build() {
	"$limit" -k 5 300 "$compiler" build "$work/source" "$@" --stdlib "$root/stdlib" --static-runtime --static-stdlib > "$work/build.log" 2>&1
}
expect_program() {
	status=0
	"$limit" -k 2 15 "$work/source/app" || status=$?
	[ "$status" = "$1" ] || fail "programme returned $status instead of $1"
}
printf 'long fixtureValue(void) { return 17; }\n' > "$work/provider.c"
"$cc" --target=arm64-apple-macos15.0 -O2 -c "$work/provider.c" -o "$work/provider.o"
cp -p "$work/provider.o" "$work/native.o"
build || fail 'native provider failed'
expect_program 17
find "$work/cache" -type f -name app.entry > "$work/entries"
[ "$(wc -l < "$work/entries" | tr -d ' ')" = 1 ] || fail 'native provider did not publish one cache entry'
while IFS= read -r entry; do shasum -a 256 "$entry"; done < "$work/entries" > "$work/entry.sha256"
shasum -a 256 "$work/source/app" > "$work/app.sha256"
rm "$work/source/app"
build || fail 'native restore failed'
grep -Fq "BUILD $work/source/app: up to date (cached)" "$work/build.log" || fail 'native provider did not restore from cache'
shasum -a 256 -c "$work/app.sha256"
# Bitcode needs the original LTO-capable driver. It is deliberately excluded
# from native provider admission, even when a previous native entry exists.
for value in 23 29; do
	printf 'long fixtureValue(void) { return %s; }\n' "$value" > "$work/provider.c"
	"$cc" --target=arm64-apple-macos15.0 -O2 -flto -c "$work/provider.c" -o "$work/provider.o"
	build || fail 'bitcode fallback failed'
	if grep -Fq "BUILD $work/source/app: up to date" "$work/build.log"; then fail 'bitcode provider incorrectly reused native cache'; fi
	expect_program "$value"
	shasum -a 256 -c "$work/entry.sha256"
done
# Explicit object mtimes are part of the validated debug-map input identity.
cp -p "$work/native.o" "$work/provider.o"
build || fail 'native recovery failed'
grep -Fq "BUILD $work/source/app: up to date (cached)" "$work/build.log" || fail 'restored native provider did not recover its entry'
shasum -a 256 -c "$work/app.sha256"
expect_program 17
for pass in cold warm; do
	build --profile=explicit || fail 'explicit LTO driver failed'
	if grep -Fq "BUILD $work/source/app: up to date" "$work/build.log"; then fail 'explicit LTO policy incorrectly reused native plan'; fi
	expect_program 17
	shasum -a 256 -c "$work/entry.sha256"
done
cat > "$work/opaque-linker" <<'LINK'
#!/bin/sh
printf 'called\n' >> "$MEH_NATIVE_DRIVER_CALLS"
printf '%s\n' "$@" >> "$MEH_NATIVE_DRIVER_ARGUMENTS"
exec "$MEH_NATIVE_DRIVER_LINKER" "$@"
LINK
chmod +x "$work/opaque-linker"
export MEH_NATIVE_DRIVER_LINKER="$(/usr/bin/xcrun --find ld)"
export MEH_NATIVE_DRIVER_CALLS="$work/calls" MEH_NATIVE_DRIVER_ARGUMENTS="$work/arguments"
for pass in cold warm; do
	build --linker "$work/opaque-linker" || fail 'opaque linker failed'
	if grep -Fq "BUILD $work/source/app: up to date" "$work/build.log"; then fail 'opaque linker reused native plan'; fi
	expect_program 17
done
[ "$(wc -l < "$work/calls" | tr -d ' ')" = 2 ] || fail 'opaque linker was skipped'
[ "$(grep -c '^-lto_library$' "$work/arguments")" = 2 ] || fail 'opaque linker lost original driver metadata'
shasum -a 256 -c "$work/entry.sha256"
shasum -a 256 "$work/source/app" > "$work/previous-app.sha256"
rm "$work/provider.o"
if build; then fail 'missing provider unexpectedly succeeded'; fi
shasum -a 256 -c "$work/previous-app.sha256"
shasum -a 256 -c "$work/entry.sha256"
echo 'Native driver cache: restoration, bitcode/explicit-LTO fallback, invalidation, recovery and failed-input preservation passed'
