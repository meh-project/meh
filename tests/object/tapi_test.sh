#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: tapi_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
tmp=$(mktemp -d /tmp/meh-tapi.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'TAPI test artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
. "$root/tests/object/source_groups.sh"
source_tapi=$(object_test_source "$root/tests/object/tapi.meh" "$tmp/source-tapi")
# Keep an unrelated undefined symbol so Apple ld stops before output layout.
# Some ld versions assert while laying out a synthetic stub-only dylib.
for choice in plain e x1; do
	case "$choice" in
		plain) targets='arm64-macos, arm64e-macos, arm64e.x1-macos' ;;
		e) targets='arm64e-macos, arm64e.x1-macos' ;;
		x1) targets='arm64e.x1-macos' ;;
	esac
	cat > "$tmp/$choice.tbd" <<EOF
--- !tapi-tbd
tbd-version: 4
targets: [ $targets ]
install-name: /usr/lib/libtarget-oracle.dylib
exports:
  - targets: [ arm64-macos ]
    symbols: [ _plain ]
  - targets: [ arm64e-macos ]
    symbols: [ _e ]
  - targets: [ arm64e.x1-macos ]
    symbols: [ _x1 ]
...
EOF
	if /usr/bin/ld -arch arm64 -platform_version macos 14.0 14.0 -dylib -u _plain -u _e -u _x1 -u _oracle_missing "$tmp/$choice.tbd" -o "$tmp/oracle.dylib" > "$tmp/$choice.log" 2>&1; then
		echo 'Apple ld unexpectedly resolved the oracle sentinel' >&2; exit 1
	fi
	grep -q '"_oracle_missing"' "$tmp/$choice.log" || { cat "$tmp/$choice.log" >&2; exit 1; }
	for symbol in plain e x1; do
		if [ "$symbol" = "$choice" ]; then
			if grep -q "\"_$symbol\"" "$tmp/$choice.log"; then cat "$tmp/$choice.log" >&2; exit 1; fi
		else
			grep -q "\"_$symbol\"" "$tmp/$choice.log" || { cat "$tmp/$choice.log" >&2; exit 1; }
		fi
	done
done
cat > "$tmp/versions.tbd" <<'EOF'
--- !tapi-tbd
tbd-version: 4
targets: [ arm64-macos ]
install-name: /usr/lib/liboracle.dylib
exports:
  - targets: [ arm64-macos ]
    symbols: [ _base, '$ld$hide$os12.0$_base', '$ld$add$os12.0$_added' ]
...
EOF
for version in 11.0 12.0 12.1; do
	if /usr/bin/ld -arch arm64 -platform_version macos "$version" 14.0 -dylib -u _base -u _added -u _oracle_missing "$tmp/versions.tbd" -o "$tmp/oracle.dylib" > "$tmp/version.log" 2>&1; then
		echo 'Apple ld unexpectedly resolved the oracle sentinel' >&2; exit 1
	fi
	grep -q '"_oracle_missing"' "$tmp/version.log" || { cat "$tmp/version.log" >&2; exit 1; }
	if [ "$version" = 12.0 ]; then missing=base; present=added; else missing=added; present=base; fi
	grep -q "\"_$missing\"" "$tmp/version.log" || { cat "$tmp/version.log" >&2; exit 1; }
	if grep -q "\"_$present\"" "$tmp/version.log"; then cat "$tmp/version.log" >&2; exit 1; fi
done
cat > "$tmp/previous.tbd" <<'EOF'
--- !tapi-tbd
tbd-version: 4
targets: [ arm64-macos ]
install-name: /usr/lib/libnew.dylib
current-version: 3.0
compatibility-version: 2.0
exports:
  - targets: [ arm64-macos ]
    symbols: [ '$ld$previous$/usr/lib/libold.dylib$1.2$1$12.0$14.0$_moved$', _moved ]
...
EOF
cat > "$tmp/moved.c" <<'EOF'
extern int moved(void); int main(void) { return moved(); }
EOF
for version in 11.0 12.0 13.0 14.0; do
	/usr/bin/clang -target "arm64-apple-macos$version" "$tmp/moved.c" "$tmp/previous.tbd" -o "$tmp/moved"
	if [ "$version" = 12.0 ] || [ "$version" = 13.0 ]; then library=old; else library=new; fi
	/usr/bin/otool -L "$tmp/moved" | grep -q "/usr/lib/lib$library.dylib" || { echo "Apple ld chose unexpected previous library for $version" >&2; exit 1; }
done
cat > "$tmp/hidden-previous.tbd" <<'EOF'
--- !tapi-tbd
tbd-version: 4
targets: [ arm64-macos ]
install-name: /usr/lib/libnew.dylib
exports:
  - targets: [ arm64-macos ]
    symbols: [ '$ld$hide$os13.0$_moved', '$ld$previous$/usr/lib/libold.dylib$1.2$1$12.0$14.0$_moved$', _moved ]
...
EOF
if /usr/bin/ld -arch arm64 -platform_version macos 13.0 14.0 -dylib -u _moved -u _oracle_missing "$tmp/hidden-previous.tbd" -o "$tmp/oracle.dylib" > "$tmp/hidden-previous.log" 2>&1; then
	echo 'Apple ld unexpectedly resolved the hidden previous symbol' >&2; exit 1
fi
grep -q '"_moved"' "$tmp/hidden-previous.log" && grep -q '"_oracle_missing"' "$tmp/hidden-previous.log" || { cat "$tmp/hidden-previous.log" >&2; exit 1; }
cat > "$tmp/objc.tbd" <<'EOF'
--- !tapi-tbd
tbd-version: 4
targets: [ arm64-macos ]
install-name: /usr/lib/libobjc-oracle.dylib
exports:
  - targets: [ arm64-macos ]
    symbols: [ _provided ]
    objc-classes: [ Thing ]
    objc-eh-types: [ Thing ]
    objc-ivars: [ Thing.value ]
...
EOF
if /usr/bin/ld -arch arm64 -platform_version macos 14.0 14.0 -dylib -u '_OBJC_CLASS_$_Thing' -u '_OBJC_METACLASS_$_Thing' -u '_OBJC_EHTYPE_$_Thing' -u '_OBJC_IVAR_$_Thing.value' -u _oracle_missing "$tmp/objc.tbd" -o "$tmp/oracle.dylib" > "$tmp/objc.log" 2>&1; then
	echo 'Apple ld unexpectedly resolved the oracle sentinel' >&2; exit 1
fi
grep -q '"_oracle_missing"' "$tmp/objc.log" || { cat "$tmp/objc.log" >&2; exit 1; }
if grep -q '"_OBJC_' "$tmp/objc.log"; then cat "$tmp/objc.log" >&2; exit 1; fi
cat > "$tmp/provided.c" <<'EOF'
extern int provided(void); int main(void) { return provided(); }
EOF
/usr/bin/clang "$tmp/provided.c" "$tmp/objc.tbd" -o "$tmp/provided"
/usr/bin/otool -L "$tmp/provided" | grep -q '/usr/lib/libobjc-oracle.dylib (compatibility version 1.0.0, current version 1.0.0)' || { echo 'Apple ld used unexpected default dylib versions' >&2; exit 1; }
export MEH_CACHE_DIR="$tmp/cache" MEH_TAPI_SDK="$(xcrun --sdk macosx --show-sdk-path)"
for backend in '' llvm; do
	MEH_BACKEND="$backend" "$compiler" test "$source_tapi" --stdlib "$root/stdlib" --static-runtime --static-stdlib --workers 1 --timeout 90
done
