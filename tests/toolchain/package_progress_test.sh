#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-package-progress.XXXXXX")
trap 'rm -rf "$tmp"' EXIT

mkdir -p "$tmp/repository"
cp "$root/package" "$tmp/repository/package"
mkdir -p "$tmp/repository/scripts" "$tmp/meh-docs"
cp "$root/scripts/source-version.sh" "$root/scripts/runtime-installer.sh" "$tmp/repository/scripts/"
printf '#!/bin/sh\nexit 0\n' > "$tmp/meh-docs/package"
chmod +x "$tmp/meh-docs/package"
package=$tmp/repository/package

cat > "$tmp/compiler" <<'EOF'
#!/bin/sh
set -eu
if [ "$1" = --version ]; then echo 'mehc dev'; exit; fi
if [ "$1" = clean ]; then exit 0; fi
if [ "$1" = tool ]; then
	case $3 in
	toolchain.freebsd-*)
		root="$MEH_PLUGIN_DIR/$3@15.1/usr"
		mkdir -p "$root/lib" "$root/include"
		: > "$root/lib/crt1.o"
		: > "$root/include/stdio.h"
		;;
	toolchain.*-linux-musl)
		arch=${3#toolchain.}
		arch=${arch%-linux-musl}
		root="$MEH_PLUGIN_DIR/$3@1.2.5-r13"
		mkdir -p "$root/lib" "$root/usr/lib"
		: > "$root/lib/ld-musl-$arch.so.1"
		: > "$root/usr/lib/Scrt1.o"
		;;
	esac
	exit 0
fi
if [ "${FAKE_PACKAGE_MODE:-}" = fail ] && [ "$4" = aarch64-unknown-linux-musl ]; then exit 7; fi
if [ "${FAKE_PACKAGE_MODE:-}" = slow ] && [ "$4" = darwin/arm64 ]; then sleep 2; fi
if [ "${FAKE_PACKAGE_MODE:-}" = interrupt ] && [ "$4" = darwin/arm64 ]; then sleep 30; fi
target=$4
leaf=${target%/*}-${target#*/}
case $target in
darwin/*) ext=dylib ;;
freebsd/*) ext=so ;;
aarch64-unknown-linux-musl) ext=so; leaf=linux-arm64-12345678 ;;
x86_64-unknown-linux-musl) ext=so; leaf=linux-x86_64-abcdef01 ;;
windows/*)
	images=$2/build/$leaf-12345678/auto
	mkdir -p "$images"
	for member in meh_runtime.dll meh_runtime.lib meh_std.dll meh_std.lib; do : >"$images/$member"; done
	exit 0
	;;
*) exit 0 ;;
esac
images=$2/build/$leaf/auto
mkdir -p "$images"
: >"$images/libmeh_runtime.$ext"
: >"$images/libmeh_std.$ext"
EOF
chmod +x "$tmp/compiler"

MEHC="$tmp/compiler" MEH_PLUGIN_DIR="$tmp/plugins" FAKE_PACKAGE_MODE=slow \
	MEH_PACKAGE_HEARTBEAT_SECONDS=1 "$package" 2> "$tmp/success"
grep -q 'package: FreeBSD arm64 sysroot: starting' "$tmp/success"
for target in linux/arm64 linux/x86_64
do
	grep -Fq "package: $target musl sysroot: starting" "$tmp/success"
	grep -Fq "package: $target: done in" "$tmp/success"
done
grep -q 'package: darwin/arm64: running for' "$tmp/success"
grep -q 'package: darwin/arm64: done in' "$tmp/success"
grep -q 'package: .*: done in' "$tmp/success"
grep -q 'package: documentation: done in' "$tmp/success"
[ "$(grep -c ': starting$' "$tmp/success")" -eq 20 ]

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
