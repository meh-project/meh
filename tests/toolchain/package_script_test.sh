#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-package-script.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "package_script_test: $*" >&2
	exit 1
}

fixture=$tmp/repository
mkdir -p "$fixture/mehc"
fixture=$(CDPATH= cd -- "$fixture" && pwd)
cp "$root/package" "$fixture/package"
sysroots=$tmp/plugins
for name in arm64 amd64
do
	mkdir -p "$sysroots/toolchain.freebsd-$name@15.1/usr/lib" "$sysroots/toolchain.freebsd-$name@15.1/usr/include"
	: >"$sysroots/toolchain.freebsd-$name@15.1/usr/lib/crt1.o"
	: >"$sysroots/toolchain.freebsd-$name@15.1/usr/include/stdio.h"
done
sysroots=$(CDPATH= cd -- "$sysroots" && pwd)
log=$tmp/invocations
cat >"$tmp/fake-mehc" <<'SH'
#!/bin/sh
set -eu
printf '%s\n' "$*" >>"$PACKAGE_TEST_LOG"
if [ "${PACKAGE_TEST_CHECK_DRIVER:-}" = 1 ]; then
	[ "$(cat "$(dirname "$0")/../lib/libmeh_runtime.dylib")" = 'driver runtime' ]
	[ "$(cat "$(dirname "$0")/../lib/libmeh_std.dylib")" = 'driver standard library' ]
fi
printf 'cross target output\n' >"$PACKAGE_TEST_ROOT/mehc/mehc"
if [ "${PACKAGE_TEST_TOOL_FAIL:-}" = 1 ] && [ "$*" = 'tool install toolchain.freebsd-arm64' ]; then exit 23; fi
case " $* " in
*" -T $PACKAGE_TEST_FAIL "*) exit 23 ;;
esac
# A successful build leaves the shared library images the plan would have put
# in its per-target build directory, because the runtime bundle step reads them
# from there. The compiler puts ordinary providers in the auto flavour.
target=
while [ "$#" -gt 0 ]
do
	if [ "$1" = -T ]; then target=$2; shift; fi
	shift
done
case ${target:-} in
'') exit 0 ;;
darwin/*) ext=dylib ;;
*) ext=so ;;
esac
leaf=${target%%/*}-${target#*/}
case $target in linux/arm64) leaf=$leaf-12345678 ;; esac
images=$PACKAGE_TEST_ROOT/build/$leaf/auto
mkdir -p "$images"
printf 'runtime image for %s\n' "$target" >"$images/libmeh_runtime.$ext"
printf 'standard library image for %s\n' "$target" >"$images/libmeh_std.$ext"
SH
chmod +x "$tmp/fake-mehc" "$fixture/package"
cp "$tmp/fake-mehc" "$fixture/mehc/mehc"
printf 'driver runtime\n' >"$fixture/mehc/libmeh_runtime.dylib"
printf 'driver standard library\n' >"$fixture/mehc/libmeh_std.dylib"

# Old flat outputs and diagnostic outputs may remain after earlier builds.
stale=$fixture/build/darwin-arm64-old
mkdir -p "$stale" "$stale/full"
printf 'stale runtime\n' >"$stale/libmeh_runtime.dylib"
printf 'diagnostic runtime\n' >"$stale/full/libmeh_runtime_full.dylib"

MEH_BACKEND= MEH_AMD64_CALLABLE_ABI= PACKAGE_TEST_LOG=$log PACKAGE_TEST_ROOT=$fixture PACKAGE_TEST_FAIL=none PACKAGE_TEST_CHECK_DRIVER=1 \
	MEH_PLUGIN_DIR=$sysroots MEHC=$fixture/mehc/mehc "$fixture/package"

[ "$(grep -c '^package ' "$log")" = 6 ] || fail "script did not invoke exactly six builds"
for name in arm64 amd64
do
	grep -Fx "tool install toolchain.freebsd-$name" "$log" >/dev/null || fail "missing FreeBSD $name tool install"
done
for target in darwin/arm64 darwin/x86_64 linux/arm64 linux/x86_64 freebsd/arm64 freebsd/x86_64
do
	invocation="package $fixture -T $target --force --stdlib $fixture/stdlib"
	case $target in
	freebsd/arm64) invocation="$invocation --sysroot $sysroots/toolchain.freebsd-arm64@15.1" ;;
	freebsd/x86_64) invocation="$invocation --sysroot $sysroots/toolchain.freebsd-amd64@15.1" ;;
	esac
	grep -Fx "$invocation" "$log" >/dev/null || fail "missing canonical $target invocation"
done
[ "$(head -n 1 "$log")" = "package $fixture -T darwin/arm64 --force --stdlib $fixture/stdlib" ] || fail "macOS arm64 package was not built before sysroot downloads"
[ "$(cat "$fixture/mehc/mehc")" = "cross target output" ] || fail "fixture did not simulate checkout compiler replacement"

# Every platform that links the Meh libraries dynamically also publishes them
# as a runtime distribution, in addition to the compiler archive.
libraries=$fixture/dist/libraries
for target in darwin/arm64 darwin/x86_64 linux/arm64 linux/x86_64 freebsd/arm64 freebsd/x86_64
do
	leaf=${target%%/*}-${target#*/}
	ext=dylib
	case $target in linux/* | freebsd/*) ext=so ;; esac
	archive=$libraries/meh-runtime-$leaf.tgz
	[ -f "$archive" ] || fail "missing $target library archive"
	tar -tzf "$archive" >"$tmp/$leaf.list" || fail "could not list $archive"
	grep -Fqx "lib/libmeh_runtime.$ext" "$tmp/$leaf.list" || fail "$target archive omitted the runtime"
	grep -Fqx "lib/libmeh_std.$ext" "$tmp/$leaf.list" || fail "$target archive omitted the standard library"
	[ "$(tar -xOzf "$archive" "lib/libmeh_runtime.$ext")" = "runtime image for $target" ] || fail "$target bundled the wrong runtime"
	[ "$(tar -xOzf "$archive" "lib/libmeh_std.$ext")" = "standard library image for $target" ] || fail "$target bundled the wrong standard library"
	installer=$libraries/install-meh-runtime-$leaf.sh
	[ -x "$installer" ] || fail "missing or unexecutable $target installer"
	grep -Fq '#--MEH-RUNTIME-ARCHIVE--' "$installer" || fail "$target installer embedded no archive"
done

# The installers are self-contained, so run one and check it unpacks the
# embedded archive on its own. Only the host platform can pass its own guard,
# so ask for the target the fixture was built for.
host_os=
host_arch=
case $(uname -s) in
Darwin) host_os=darwin; host_ext=dylib ;;
Linux) host_os=linux; host_ext=so ;;
FreeBSD) host_os=freebsd; host_ext=so ;;
esac
case $(uname -m) in
arm64 | aarch64) host_arch=arm64 ;;
x86_64 | amd64) host_arch=x86_64 ;;
esac
if [ -n "$host_os" ] && [ -n "$host_arch" ]; then
	host_leaf=$host_os-$host_arch
	prefix=$tmp/runtime-prefix
	MEH_PREFIX=$prefix sh "$libraries/install-meh-runtime-$host_leaf.sh" >"$tmp/install.log" 2>&1 || {
		cat "$tmp/install.log" >&2
		fail "$host_leaf installer could not install"
	}
	[ -f "$prefix/lib/libmeh_runtime.$host_ext" ] || fail "$host_leaf installer placed no runtime"
	[ -f "$prefix/lib/libmeh_std.$host_ext" ] || fail "$host_leaf installer placed no standard library"
else
	echo "package script: skipping installer execution check on unsupported host ${host_os:-unknown}/${host_arch:-unknown}"
fi

failure_target=$(sed -n '/^package /{s/.* -T \([^ ]*\) --force.*/\1/p;q;}' "$log")
: >"$log"
cp "$tmp/fake-mehc" "$fixture/mehc/mehc"
if (cd / && PACKAGE_TEST_LOG=$log PACKAGE_TEST_ROOT=$fixture PACKAGE_TEST_FAIL=$failure_target \
	MEH_PLUGIN_DIR=$sysroots MEHC=$fixture/mehc/mehc "$fixture/package")
then
	fail "target failure was ignored"
fi
[ "$(grep -c '^package ' "$log")" = 1 ] || fail "script continued after a target failure"

: >"$log"
cp "$tmp/fake-mehc" "$fixture/mehc/mehc"
if PACKAGE_TEST_LOG=$log PACKAGE_TEST_ROOT=$fixture PACKAGE_TEST_FAIL=none PACKAGE_TEST_TOOL_FAIL=1 \
	MEH_PLUGIN_DIR=$sysroots MEHC=$fixture/mehc/mehc "$fixture/package"
then
	fail "tool install failure was ignored"
fi
[ "$(grep -c '^package ' "$log")" = 1 ] || fail "script built a target after tool install failure"
[ "$(head -n 1 "$log")" = "package $fixture -T darwin/arm64 --force --stdlib $fixture/stdlib" ] || fail "sysroot failure prevented the first macOS arm64 package"

# An exact tagged release can resume even if its build tree was removed.
git init -q --template= "$fixture"
git -C "$fixture" add package
git -C "$fixture" -c user.name=Fixture -c user.email=fixture@example.test \
	-c commit.gpgsign=false commit -qm 'Prepare package fixture'
git -C "$fixture" -c user.name=Fixture -c user.email=fixture@example.test \
	-c tag.gpgSign=false tag -a v0.78.8 -m Fixture
payload=$tmp/release/repository
mkdir -p "$payload/bin" "$payload/lib"
for binary in mehc mehshape meh-tools mld mob; do : >"$payload/bin/$binary"; done
printf 'archived runtime\n' >"$payload/lib/libmeh_runtime.dylib"
printf 'archived stdlib\n' >"$payload/lib/libmeh_std.dylib"
tar -czf "$fixture/dist/repository-0.78.8-darwin-arm64.tgz" -C "$tmp/release" repository
tar -czf "$fixture/dist/repository-0.78.8-freebsd-arm64.tgz" -C "$tmp/release" repository/bin
printf 'archived FreeBSD runtime\n' >"$payload/lib/libmeh_runtime.so"
printf 'archived FreeBSD stdlib\n' >"$payload/lib/libmeh_std.so"
tar -czf "$fixture/dist/repository-0.78.8-freebsd-x86_64.tgz" -C "$tmp/release" \
	repository/bin repository/lib/libmeh_runtime.so repository/lib/libmeh_std.so
printf 'interrupted archive\n' >"$fixture/dist/repository-0.78.8-linux-arm64.tgz"
rm -rf "$fixture/build/darwin-arm64" "$fixture/build/freebsd-x86_64"
rm "$libraries/meh-runtime-freebsd-x86_64.tgz" "$libraries/install-meh-runtime-freebsd-x86_64.sh"
export PACKAGE_TEST_LOG="$log" PACKAGE_TEST_ROOT="$fixture" PACKAGE_TEST_FAIL=none
export MEH_PLUGIN_DIR="$sysroots" MEHC="$tmp/fake-mehc"
: >"$log"
"$fixture/package" >"$tmp/resume.log" 2>&1
[ "$(grep -c '^package ' "$log")" = 4 ] || fail "resume did not build precisely the missing or damaged archives"
! grep -q ' -T darwin/arm64 ' "$log" || fail "resume rebuilt the existing Darwin archive"
grep -q 'toolchain.freebsd-arm64' "$log" || fail "resume reused the old static FreeBSD archive"
grep -q ' -T freebsd/arm64 ' "$log" || fail "resume did not rebuild the old static FreeBSD archive"
! grep -q 'toolchain.freebsd-amd64' "$log" || fail "resume installed a sysroot for a completed FreeBSD package"
! grep -q ' -T freebsd/x86_64 ' "$log" || fail "resume rebuilt the completed FreeBSD archive"
grep -q ' -T linux/arm64 ' "$log" || fail "resume skipped a damaged archive"
archive=$libraries/meh-runtime-darwin-arm64.tgz
[ "$(tar -xOzf "$archive" 'lib/libmeh_runtime.dylib')" = 'archived runtime' ] || fail "resume did not use the archived runtime"
archive=$libraries/meh-runtime-freebsd-x86_64.tgz
for library in libmeh_runtime.so libmeh_std.so
do
	tar -xOzf "$archive" "lib/$library" >"$tmp/resumed-library"
	cmp -s "$tmp/resumed-library" "$payload/lib/$library" || fail "resume did not restore the archived $library"
done
[ -x "$libraries/install-meh-runtime-freebsd-x86_64.sh" ] || fail "resume did not restore the FreeBSD installer"
"$fixture/package" >"$tmp/resume-warm.log" 2>&1
grep -Fq 'matching release bundle already exists' "$tmp/resume-warm.log" || fail "resume regenerated a matching runtime bundle"
: >"$log"
"$fixture/package" --force >"$tmp/rebuild.log" 2>&1
[ "$(grep -c '^package ' "$log")" = 6 ] || fail "--force did not rebuild every target"

echo "package script: ok"
