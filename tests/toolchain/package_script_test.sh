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
mkdir -p "$fixture/scripts" "$tmp/meh-docs"
cp "$root/scripts/source-version.sh" "$root/scripts/runtime-installer.sh" "$fixture/scripts/"
printf '#!/bin/sh\ntest -n "$MEH_BUILD_DATE"\n' > "$tmp/meh-docs/package"
chmod +x "$tmp/meh-docs/package"
format=${1:-zip}
case $format in zip|tgz) ;; *) fail "unknown test format $format" ;; esac

run_package()
{
	case $format in
	zip) "$fixture/package" "$@" ;;
	tgz) "$fixture/package" --format tgz "$@" ;;
	esac
}

archive_members()
{
	case $1 in
	*.zip) unzip -Z1 "$1" ;;
	*.tgz) tar -tzf "$1" ;;
	esac
}

archive_read()
{
	case $1 in
	*.zip) unzip -p "$1" "$2" ;;
	*.tgz) tar -xOzf "$1" "$2" ;;
	esac
}

release_archive()
(
	output=$1
	shift
	case $output in
	*.zip) rm -f "$output"; cd "$tmp/release"; zip -qr "$output" "$@" ;;
	*.tgz) tar -czf "$output" -C "$tmp/release" "$@" ;;
	esac
)
sysroots=$tmp/plugins
for name in arm64 amd64
do
	mkdir -p "$sysroots/toolchain.freebsd-$name@15.1/usr/lib" "$sysroots/toolchain.freebsd-$name@15.1/usr/include"
	: >"$sysroots/toolchain.freebsd-$name@15.1/usr/lib/crt1.o"
	: >"$sysroots/toolchain.freebsd-$name@15.1/usr/include/stdio.h"
done
for name in aarch64 x86_64
do
	sysroot=$sysroots/toolchain.$name-linux-musl@1.2.5-r13
	mkdir -p "$sysroot/lib" "$sysroot/usr/lib"
	: >"$sysroot/lib/ld-musl-$name.so.1"
	: >"$sysroot/usr/lib/Scrt1.o"
done
sysroots=$(CDPATH= cd -- "$sysroots" && pwd)
log=$tmp/invocations
cat >"$tmp/fake-mehc" <<'SH'
#!/bin/sh
set -eu
if [ "$1" = --version ]; then echo 'mehc dev'; exit; fi
if [ "$1 ${2:-}" = 'tool status' ]; then exit 2; fi
printf '%s\n' "$*" >>"$PACKAGE_TEST_LOG"
if [ "${PACKAGE_TEST_CHECK_DRIVER:-}" = 1 ]; then
	[ "$(cat "$(dirname "$0")/../lib/libmeh_runtime.dylib")" = 'driver runtime' ]
	[ "$(cat "$(dirname "$0")/../lib/libmeh_std.dylib")" = 'driver standard library' ]
fi
if [ "$1" = clean ]; then
	if [ "${PACKAGE_TEST_CLEAN_FAIL:-}" = 1 ]; then exit 23; fi
	rm -f "$PACKAGE_TEST_ROOT/mehc/mehc"
	exit 0
fi
if [ "$1" = package ] && [ "${PACKAGE_TEST_CHECK_DRIVER:-}" = 1 ]; then
	[ ! -e "$PACKAGE_TEST_ROOT/mehc/mehc.exe" ]
	[ ! -e "$PACKAGE_TEST_ROOT/mehc/meh_runtime.dll" ]
	[ ! -e "$PACKAGE_TEST_ROOT/tools/mob/meh_std.lib" ]
fi
printf 'cross target output\n' >"$PACKAGE_TEST_ROOT/mehc/mehc"
chmod +x "$PACKAGE_TEST_ROOT/mehc/mehc"
if [ "$*" = "tool install ${PACKAGE_TEST_TOOL_FAIL:-}" ]; then exit 23; fi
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
leaf=${target%%/*}-${target#*/}
case $target in
'') exit 0 ;;
darwin/*) ext=dylib ;;
aarch64-unknown-linux-musl) ext=so; leaf=linux-arm64-12345678 ;;
x86_64-unknown-linux-musl) ext=so; leaf=linux-x86_64-abcdef01 ;;
windows/*)
	images=$PACKAGE_TEST_ROOT/build/$leaf-12345678/auto
	mkdir -p "$images"
	for member in meh_runtime.dll meh_runtime.lib meh_std.dll meh_std.lib
	do printf '%s for %s\n' "$member" "$target" >"$images/$member"; done
	exit 0
	;;
*) ext=so ;;
esac
images=$PACKAGE_TEST_ROOT/build/$leaf/auto
mkdir -p "$images"
printf 'runtime image for %s\n' "$target" >"$images/libmeh_runtime.$ext"
printf 'standard library image for %s\n' "$target" >"$images/libmeh_std.$ext"
SH
chmod +x "$tmp/fake-mehc" "$fixture/package"
cp "$tmp/fake-mehc" "$fixture/mehc/mehc"
printf 'driver runtime\n' >"$fixture/mehc/libmeh_runtime.dylib"
printf 'driver standard library\n' >"$fixture/mehc/libmeh_std.dylib"
mkdir -p "$fixture/tools/mob"
touch "$fixture/mehc/mehc.exe" "$fixture/mehc/meh_runtime.dll" "$fixture/tools/mob/meh_std.lib"

# Old flat outputs and diagnostic outputs may remain after earlier builds.
stale=$fixture/build/darwin-arm64-old
mkdir -p "$stale" "$stale/full"
printf 'stale runtime\n' >"$stale/libmeh_runtime.dylib"
printf 'diagnostic runtime\n' >"$stale/full/libmeh_runtime_full.dylib"
for name in arm64 x86_64
do
	stale=$fixture/build/linux-$name/auto
	mkdir -p "$stale"
	printf 'glibc runtime\n' >"$stale/libmeh_runtime.so"
	printf 'glibc standard library\n' >"$stale/libmeh_std.so"
done

( MEH_BACKEND= MEH_AMD64_CALLABLE_ABI= PACKAGE_TEST_LOG=$log PACKAGE_TEST_ROOT=$fixture PACKAGE_TEST_FAIL=none PACKAGE_TEST_CHECK_DRIVER=1 \
	MEH_PLUGIN_DIR=$sysroots MEHC=$fixture/mehc/mehc run_package )

[ "$(grep -c '^package ' "$log")" = 7 ] || fail "script did not invoke exactly seven builds"
for name in arm64 amd64
do
	grep -Fx "tool install toolchain.freebsd-$name" "$log" >/dev/null || fail "missing FreeBSD $name tool install"
done
for name in aarch64 x86_64
do
	grep -Fx "tool install toolchain.$name-linux-musl" "$log" >/dev/null || fail "missing Linux $name tool install"
done
for target in darwin/arm64 darwin/x86_64 linux/arm64 linux/x86_64 freebsd/arm64 freebsd/x86_64
do
	triple=$target
	set --
	case $target in
	darwin/*) set -- --macos-version 15.0 ;;
	linux/arm64)
		triple=aarch64-unknown-linux-musl
		set -- --sysroot "$sysroots/toolchain.aarch64-linux-musl@1.2.5-r13"
		;;
	linux/x86_64)
		triple=x86_64-unknown-linux-musl
		set -- --sysroot "$sysroots/toolchain.x86_64-linux-musl@1.2.5-r13"
		;;
	freebsd/arm64) set -- --sysroot "$sysroots/toolchain.freebsd-arm64@15.1" ;;
	freebsd/x86_64) set -- --sysroot "$sysroots/toolchain.freebsd-amd64@15.1" ;;
	esac
	invocation="package $fixture -T $triple --format tgz --force --stdlib $fixture/stdlib${*:+ $*}"
	grep -Fx "$invocation" "$log" >/dev/null || fail "missing canonical $target invocation"
done
grep -Fxq "package $fixture -T windows/x86_64 --format $format --force --stdlib $fixture/stdlib --shared-runtime external" "$log" ||
	fail "missing Windows AMD64 shared compiler build"
[ "$(head -n 1 "$log")" = "clean $fixture" ] || fail "package did not clean before the first build"
[ "$(sed -n '2p' "$log")" = "package $fixture -T darwin/arm64 --format tgz --force --stdlib $fixture/stdlib --macos-version 15.0" ] || fail "macOS arm64 package was not built before sysroot downloads"
[ "$(cat "$fixture/mehc/mehc")" = "cross target output" ] || fail "fixture did not simulate checkout compiler replacement"

# Every platform that links the Meh libraries dynamically also publishes them
# as a runtime distribution, in addition to the compiler archive.
libraries=$fixture/dist/libraries
for target in darwin/arm64 darwin/x86_64 linux/arm64 linux/x86_64 freebsd/arm64 freebsd/x86_64
do
	leaf=${target%%/*}-${target#*/}
	ext=dylib
	image_target=$target
	case $target in
	linux/arm64) ext=so; image_target=aarch64-unknown-linux-musl ;;
	linux/x86_64) ext=so; image_target=x86_64-unknown-linux-musl ;;
	freebsd/*) ext=so ;;
	esac
	archive=$libraries/meh-runtime-dev-$leaf.tgz
	[ -f "$archive" ] || fail "missing $target library archive"
	archive_members "$archive" >"$tmp/$leaf.list" || fail "could not list $archive"
	grep -Fqx "lib/libmeh_runtime.$ext" "$tmp/$leaf.list" || fail "$target archive omitted the runtime"
	grep -Fqx "lib/libmeh_std.$ext" "$tmp/$leaf.list" || fail "$target archive omitted the standard library"
	[ "$(archive_read "$archive" "lib/libmeh_runtime.$ext")" = "runtime image for $image_target" ] || fail "$target bundled the wrong runtime"
	[ "$(archive_read "$archive" "lib/libmeh_std.$ext")" = "standard library image for $image_target" ] || fail "$target bundled the wrong standard library"
	installer=$libraries/install-meh-runtime-dev-$leaf.sh
	[ -x "$installer" ] || fail "missing or unexecutable $target installer"
	grep -Fq '#--MEH-RUNTIME-ARCHIVE--' "$installer" || fail "$target installer embedded no archive"
done
windows_archive=$libraries/meh-runtime-dev-windows-x86_64.$format
for member in meh_runtime.dll meh_runtime.lib meh_std.dll meh_std.lib
do
	[ "$(archive_read "$windows_archive" "bin/$member")" = "$member for windows/x86_64" ] ||
		fail "Windows runtime bundle omitted $member"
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
	MEH_PREFIX=$prefix sh "$libraries/install-meh-runtime-dev-$host_leaf.sh" >"$tmp/install.log" 2>&1 || {
		cat "$tmp/install.log" >&2
		fail "$host_leaf installer could not install"
	}
	[ -f "$prefix/lib/libmeh_runtime.$host_ext" ] || fail "$host_leaf installer placed no runtime"
	[ -f "$prefix/lib/libmeh_std.$host_ext" ] || fail "$host_leaf installer placed no standard library"
else
	echo "package script: skipping installer execution check on unsupported host ${host_os:-unknown}/${host_arch:-unknown}"
fi

failure_target=$(sed -n '/^package /{s/.* -T \([^ ]*\) --format .*/\1/p;q;}' "$log")
: >"$log"
if ( PACKAGE_TEST_LOG=$log PACKAGE_TEST_ROOT=$fixture PACKAGE_TEST_FAIL=none PACKAGE_TEST_CLEAN_FAIL=1 \
	MEH_PLUGIN_DIR=$sysroots MEHC="$tmp/fake-mehc" run_package ) >"$tmp/clean-failure.log" 2>&1
then
	fail "clean failure was ignored"
fi
[ "$(cat "$log")" = "clean $fixture" ] || fail "script packaged after a clean failure"

: >"$log"
cp "$tmp/fake-mehc" "$fixture/mehc/mehc"
if (cd / && PACKAGE_TEST_LOG=$log PACKAGE_TEST_ROOT=$fixture PACKAGE_TEST_FAIL=$failure_target \
	MEH_PLUGIN_DIR=$sysroots MEHC=$fixture/mehc/mehc run_package)
then
	fail "target failure was ignored"
fi
[ "$(grep -c '^package ' "$log")" = 1 ] || fail "script continued after a target failure"

: >"$log"
cp "$tmp/fake-mehc" "$fixture/mehc/mehc"
if ( PACKAGE_TEST_LOG=$log PACKAGE_TEST_ROOT=$fixture PACKAGE_TEST_FAIL=none PACKAGE_TEST_TOOL_FAIL=toolchain.freebsd-arm64 \
	MEH_PLUGIN_DIR=$sysroots MEHC=$fixture/mehc/mehc run_package )
then
	fail "tool install failure was ignored"
fi
[ "$(grep -c '^package ' "$log")" = 1 ] || fail "script built a target after tool install failure"
[ "$(sed -n '2p' "$log")" = "package $fixture -T darwin/arm64 --format tgz --force --stdlib $fixture/stdlib --macos-version 15.0" ] || fail "sysroot failure prevented the first macOS arm64 package"

export PACKAGE_TEST_LOG="$log" PACKAGE_TEST_ROOT="$fixture" PACKAGE_TEST_FAIL=none
export MEH_PLUGIN_DIR="$sysroots" MEHC="$tmp/fake-mehc"
if ( PACKAGE_TEST_TOOL_FAIL=toolchain.aarch64-linux-musl run_package ) >"$tmp/failure.log" 2>&1; then
	fail "Linux tool install failure was ignored"
fi
grep -q 'package: linux/arm64 musl sysroot: failed after .* (exit 23)' "$tmp/failure.log" || fail "missing Linux tool failure"
for missing in lib/ld-musl-aarch64.so.1 usr/lib/Scrt1.o
do
	sysroot=$sysroots/toolchain.aarch64-linux-musl@1.2.5-r13
	rm "$sysroot/$missing"
	: >"$log"
	if run_package >"$tmp/failure.log" 2>&1; then fail "Linux sysroot was accepted without $missing"; fi
	grep -Fxq "error: incomplete linux/arm64 musl sysroot: $sysroot" "$tmp/failure.log" || fail "missing Linux sysroot diagnostic"
	! grep -q ' -T aarch64-unknown-linux-musl ' "$log" || fail "built with an incomplete Linux sysroot"
	: >"$sysroot/$missing"
done

conflict=$fixture/build/linux-arm64-conflict/auto
mkdir -p "$conflict"
: >"$conflict/libmeh_runtime.so"
if run_package >"$tmp/failure.log" 2>&1; then fail "ambiguous Linux libraries were accepted"; fi
for path in "$fixture/build/linux-arm64-12345678/auto" "$conflict"
do
	grep -Fq "$path" "$tmp/failure.log" || fail "missing conflicting build path $path"
done
rm -rf "$conflict"

# An exact tagged release can resume even if its build tree was removed.
git init -q --template= "$fixture"
git -C "$fixture" add package
git -C "$fixture" -c user.name=Fixture -c user.email=fixture@example.test \
	-c commit.gpgsign=false commit -qm 'Prepare package fixture'
git -C "$fixture" -c user.name=Fixture -c user.email=fixture@example.test \
	-c tag.gpgSign=false tag -a v0.78.8 -m Fixture
payload=$tmp/release/repository
mkdir -p "$payload/bin" "$payload/lib"
for binary in mehc meh-tools mld mob mehdoc mehdep mehprof mehloc mehlange; do : >"$payload/bin/$binary"; done

# Write an ELF64 executable header and a PT_INTERP entry for file(1).
elf_compiler()
{
	{
		printf '\177ELF\002\001\001\000\000\000\000\000\000\000\000\000'
		printf '\002\000'
		case $1 in
		arm64) printf '\267\000' ;;
		x86_64) printf '\076\000' ;;
		esac
		printf '\001\000\000\000\000\000\000\000\000\000\000\000\100\000\000\000\000\000\000\000'
		printf '\000\000\000\000\000\000\000\000\000\000\000\000\100\000\070\000\001\000\000\000\000\000\000\000'
		printf '\003\000\000\000\004\000\000\000\170\000\000\000\000\000\000\000'
		printf '\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000'
		printf '\050\000\000\000\000\000\000\000\050\000\000\000\000\000\000\000\001\000\000\000\000\000\000\000'
		printf '%s\000' "$2"
		dd if=/dev/zero bs=1 count=$((39 - ${#2})) 2>/dev/null
	} >"$payload/bin/mehc"
}

linux_archive()
{
	printf 'archived Linux %s runtime\n' "$1" >"$payload/lib/libmeh_runtime.so"
	printf 'archived Linux %s stdlib\n' "$1" >"$payload/lib/libmeh_std.so"
	output=$fixture/dist/repository-0.78.8-linux-$1.tgz
	shift
	release_archive "$output" repository/bin repository/lib/libmeh_runtime.so repository/lib/libmeh_std.so "$@"
}

printf 'archived runtime\n' >"$payload/lib/libmeh_runtime.dylib"
printf 'archived stdlib\n' >"$payload/lib/libmeh_std.dylib"
release_archive "$fixture/dist/repository-0.78.8-darwin-arm64.tgz" repository
release_archive "$fixture/dist/repository-0.78.8-freebsd-arm64.tgz" repository/bin
printf 'archived FreeBSD runtime\n' >"$payload/lib/libmeh_runtime.so"
printf 'archived FreeBSD stdlib\n' >"$payload/lib/libmeh_std.so"
release_archive "$fixture/dist/repository-0.78.8-freebsd-x86_64.tgz" \
	repository/bin repository/lib/libmeh_runtime.so repository/lib/libmeh_std.so
for binary in mehc meh-tools mld mob mehdoc mehdep mehprof mehloc mehlange; do : >"$payload/bin/$binary.exe"; done
for member in meh_runtime.dll meh_runtime.lib meh_std.dll meh_std.lib
do printf 'archived %s\n' "$member" >"$payload/bin/$member"; done
mkdir -p "$payload/stdlib/runtime" "$payload/stdlib/os"
for module in runtime os; do : >"$payload/stdlib/$module/manifest.json"; done
release_archive "$fixture/dist/repository-0.78.8-windows-x86_64.$format" repository/bin repository/stdlib
rm "$payload"/bin/*.exe "$payload"/bin/*.dll "$payload"/bin/*.lib
rm -rf "$fixture/build/windows-x86_64-12345678"
rm "$windows_archive"
elf_compiler arm64 /lib/ld-linux-aarch64.so.1
linux_archive arm64
printf 'interrupted archive\n' >"$fixture/dist/repository-0.78.8-linux-x86_64.tgz"
rm -rf "$fixture/build/darwin-arm64" "$fixture/build/freebsd-x86_64"
windows_archive=$libraries/meh-runtime-0.78.8-windows-x86_64.$format
: >"$log"
run_package >"$tmp/resume.log" 2>&1
[ "$(grep -c '^package ' "$log")" = 4 ] || fail "resume did not build precisely the missing or damaged archives"
! grep -q ' -T darwin/arm64 ' "$log" || fail "resume rebuilt the existing Darwin archive"
grep -q 'toolchain.freebsd-arm64' "$log" || fail "resume reused the old static FreeBSD archive"
grep -q ' -T freebsd/arm64 ' "$log" || fail "resume did not rebuild the old static FreeBSD archive"
! grep -q 'toolchain.freebsd-amd64' "$log" || fail "resume installed a sysroot for a completed FreeBSD package"
! grep -q ' -T freebsd/x86_64 ' "$log" || fail "resume rebuilt the completed FreeBSD archive"
grep -q ' -T aarch64-unknown-linux-musl ' "$log" || fail "resume reused a glibc archive"
grep -q ' -T x86_64-unknown-linux-musl ' "$log" || fail "resume skipped a damaged Linux archive"
archive=$libraries/meh-runtime-0.78.8-darwin-arm64.tgz
[ "$(archive_read "$archive" 'lib/libmeh_runtime.dylib')" = 'archived runtime' ] || fail "resume did not use the archived runtime"
archive=$libraries/meh-runtime-0.78.8-freebsd-x86_64.tgz
for library in libmeh_runtime.so libmeh_std.so
do
	archive_read "$archive" "lib/$library" >"$tmp/resumed-library"
	archive_read "$fixture/dist/repository-0.78.8-freebsd-x86_64.tgz" "repository/lib/$library" >"$tmp/archived-library"
	cmp -s "$tmp/resumed-library" "$tmp/archived-library" || fail "resume did not restore the archived $library"
done
[ -x "$libraries/install-meh-runtime-0.78.8-freebsd-x86_64.sh" ] || fail "resume did not restore the FreeBSD installer"
! grep -q ' -T windows/x86_64 ' "$log" || fail "resume rebuilt the completed Windows archive"
for member in meh_runtime.dll meh_runtime.lib meh_std.dll meh_std.lib
do
	[ "$(archive_read "$windows_archive" "bin/$member")" = "archived $member" ] ||
		fail "resume did not restore the archived Windows $member"
done

elf_compiler x86_64 /lib/ld-musl-x86_64.so.1
linux_archive arm64
linux_archive x86_64
: >"$log"
run_package >"$tmp/resume-wrong-arch.log" 2>&1
grep -q ' -T aarch64-unknown-linux-musl ' "$log" || fail "resume reused a Linux archive for the wrong architecture"
! grep -Fq 'x86_64-linux-musl' "$log" || fail "resume installed a sysroot for the valid AMD64 archive"
! grep -Fq 'x86_64-unknown-linux-musl' "$log" || fail "resume rebuilt the valid AMD64 archive"

elf_compiler arm64 /lib/ld-musl-aarch64.so.1
mkdir "$payload/mehc"
printf 'MZ Windows compiler\n' >"$payload/mehc/mehc.exe"
linux_archive arm64 repository/mehc/mehc.exe
rm -r "$payload/mehc"
: >"$log"
run_package >"$tmp/resume-windows-member.log" 2>&1
grep -q ' -T aarch64-unknown-linux-musl ' "$log" || fail "resume reused a Linux archive containing mehc.exe"
! grep -q ' -T x86_64-unknown-linux-musl ' "$log" || fail "resume rebuilt the unaffected Linux AMD64 archive"

linux_archive arm64
rm -rf "$fixture/build/linux-arm64-12345678" "$fixture/build/linux-x86_64-abcdef01"
mkdir "$tmp/unused-sysroots"
mv "$sysroots"/toolchain.*-linux-musl@* "$tmp/unused-sysroots/"
: >"$log"
run_package >"$tmp/resume-warm.log" 2>&1
grep -Fq 'matching release bundle already exists' "$tmp/resume-warm.log" || fail "resume regenerated a matching runtime bundle"
! grep -q 'linux-musl' "$log" || fail "resume installed a sysroot or rebuilt a valid musl archive"
for arch in arm64 x86_64
do
	archive=$libraries/meh-runtime-0.78.8-linux-$arch.tgz
	[ "$(archive_read "$archive" lib/libmeh_runtime.so)" = "archived Linux $arch runtime" ] || fail "resume used the wrong Linux $arch runtime"
	[ "$(archive_read "$archive" lib/libmeh_std.so)" = "archived Linux $arch stdlib" ] || fail "resume used the wrong Linux $arch stdlib"
done
mv "$tmp/unused-sysroots/"* "$sysroots/"
: >"$log"
run_package --force >"$tmp/rebuild.log" 2>&1
[ "$(grep -c '^package ' "$log")" = 7 ] || fail "--force did not rebuild every target"

echo "package script (Windows $format): ok"
