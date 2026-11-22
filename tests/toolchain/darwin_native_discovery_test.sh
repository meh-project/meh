#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: darwin_native_discovery_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
export TMPDIR=${TMPDIR:-/tmp/meh-build}
mkdir -p "$TMPDIR"
tmp=$(mktemp -d "$TMPDIR/meh-native-discovery.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Native discovery artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
developer=$(/usr/bin/xcode-select -p)
sdk=$(/usr/bin/xcrun --sdk macosx --show-sdk-path)
export MEH_CACHE_DIR="$tmp/cache" CC="$tmp/no-cc" CXX="$tmp/no-cxx" MEH_BACKEND=
unset DEVELOPER_DIR TOOLCHAINS SDKROOT
mkdir "$tmp/source"
cat > "$tmp/source/main.meh" <<'MEH'
@inc os
fn main() int64
{
 if os.Setenv("MEH_DISCOVERY_PROBE", "native") != nil { ret 1 }
 value, present = os.Getenv("MEH_DISCOVERY_PROBE")
 if !present or value != "native" { ret 2 }
 println("native discovery probe passed")
 ret 0
}
MEH
profile='(version 1)(allow default)(deny process-exec (literal "/usr/bin/xcrun") (literal "/usr/bin/xcode-select") (literal "/usr/bin/plutil"))(deny file-read* (literal "/usr/bin/xcrun") (literal "/usr/bin/xcode-select") (literal "/usr/bin/plutil"))'
build()
{
 log=$1; shift
 /usr/bin/sandbox-exec -p "$profile" "$compiler" build "$tmp/source/main.meh" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib --linker mld "$@" > "$log" 2>&1 || { cat "$log" >&2; exit 1; }
}
build "$tmp/cold.log" --strip always -o "$tmp/app"
MEH_LEAK=1 "$tmp/app" > "$tmp/run.log" 2>&1
grep -q '^meh leak report: 0 object(s) never freed' "$tmp/run.log"
/usr/bin/codesign --verify --strict "$tmp/app"
before=$(/usr/bin/stat -f '%i:%m' "$tmp/app")
# Equivalent explicit selections preserve the same effective tools and inputs.
export DEVELOPER_DIR="$developer" TOOLCHAINS=com.apple.dt.toolchain.XcodeDefault SDKROOT="$sdk"
build "$tmp/warm.log" --strip always -o "$tmp/app"
grep -q 'up to date (cached)' "$tmp/warm.log"
test "$before" = "$(/usr/bin/stat -f '%i:%m' "$tmp/app")"
for selection in DEVELOPER_DIR TOOLCHAINS SDKROOT; do
 case "$selection" in
  DEVELOPER_DIR) invalid="$tmp/missing developer" ;;
  TOOLCHAINS) invalid=org.example.missing-toolchain ;;
  SDKROOT) invalid=macosx99.9 ;;
 esac
 if /usr/bin/sandbox-exec -p "$profile" env "$selection=$invalid" "$compiler" build "$tmp/source/main.meh" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib --linker mld --strip always -o "$tmp/app" > "$tmp/$selection.log" 2>&1; then
  echo "invalid $selection silently fell back" >&2; exit 1
 fi
 grep -q 'error:' "$tmp/$selection.log"
 test "$before" = "$(/usr/bin/stat -f '%i:%m' "$tmp/app")"
done
# CLI SDK selection takes precedence even while resolving assembly/debug tools.
export SDKROOT=macosx99.9
build "$tmp/debug.log" --sysroot "$sdk" --debug-info --strip always -o "$tmp/debug app"
/usr/bin/codesign --verify --strict "$tmp/debug app"
env -u SDKROOT /usr/bin/dwarfdump --verify "$tmp/debug app.dSYM"
"$tmp/debug app"
# Keep Apple's explicit external linker covered independently of the internal
# linker's discovery-tool sandbox.
env -u SDKROOT -u CC -u CXX "$compiler" build "$tmp/source/main.meh" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib --strip always --linker /usr/bin/ld -o "$tmp/apple" > "$tmp/apple.log" 2>&1 || { cat "$tmp/apple.log" >&2; exit 1; }
"$tmp/apple"
printf 'Native SDK/tool discovery: fresh and warm links, explicit failures, SDK precedence, debug and zero leaks passed with discovery executables denied\n'
