#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-package-progress.XXXXXX")
trap 'rm -rf "$tmp"' EXIT

mkdir -p "$tmp/repository"
cp "$root/package" "$tmp/repository/package"
package=$tmp/repository/package

cat > "$tmp/compiler" <<'EOF'
#!/bin/sh
set -eu
if [ "$1" = tool ]; then
	name=${3#toolchain.freebsd-}
	root="$MEH_PLUGIN_DIR/toolchain.freebsd-$name@15.1/usr"
	mkdir -p "$root/lib" "$root/include"
	: > "$root/lib/crt1.o"
	: > "$root/include/stdio.h"
	exit 0
fi
if [ "${FAKE_PACKAGE_MODE:-}" = fail ] && [ "$4" = linux/arm64 ]; then exit 7; fi
if [ "${FAKE_PACKAGE_MODE:-}" = slow ] && [ "$4" = darwin/arm64 ]; then sleep 2; fi
if [ "${FAKE_PACKAGE_MODE:-}" = interrupt ] && [ "$4" = darwin/arm64 ]; then sleep 30; fi
target=$4
case $target in
darwin/*) ext=dylib ;;
linux/* | freebsd/*) ext=so ;;
*) exit 0 ;;
esac
images=$2/build/${target%/*}-${target#*/}/auto
mkdir -p "$images"
: >"$images/libmeh_runtime.$ext"
: >"$images/libmeh_std.$ext"
EOF
chmod +x "$tmp/compiler"

MEHC="$tmp/compiler" MEH_PLUGIN_DIR="$tmp/plugins" FAKE_PACKAGE_MODE=slow \
	MEH_PACKAGE_HEARTBEAT_SECONDS=1 "$package" 2> "$tmp/success"
grep -q 'package: FreeBSD arm64 sysroot: starting' "$tmp/success"
grep -q 'package: darwin/arm64: running for' "$tmp/success"
grep -q 'package: darwin/arm64: done in' "$tmp/success"
grep -q 'package: .*: done in' "$tmp/success"
[ "$(grep -c ': starting$' "$tmp/success")" -eq 14 ]

if MEHC="$tmp/compiler" MEH_PLUGIN_DIR="$tmp/plugins" FAKE_PACKAGE_MODE=fail \
	"$package" 2> "$tmp/failure"; then
	echo 'package_progress_test: expected failure' >&2
	exit 1
fi
grep -q 'package: linux/arm64: failed after .* (exit 7)' "$tmp/failure"
! grep -q 'package: linux/arm64: done in' "$tmp/failure"

MEHC="$tmp/compiler" MEH_PLUGIN_DIR="$tmp/plugins" FAKE_PACKAGE_MODE=interrupt \
	MEH_PACKAGE_HEARTBEAT_SECONDS=1 "$package" 2> "$tmp/interrupted" &
pid=$!
sleep 2
kill -TERM "$pid"
wait "$pid" 2>/dev/null || true
grep -q 'package: darwin/arm64: interrupted after' "$tmp/interrupted"
before=$(wc -l < "$tmp/interrupted")
sleep 2
after=$(wc -l < "$tmp/interrupted")
[ "$before" -eq "$after" ] || { echo 'package_progress_test: heartbeat survived interruption' >&2; exit 1; }

echo 'package progress: ok'
