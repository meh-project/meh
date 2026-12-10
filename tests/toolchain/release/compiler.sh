#!/bin/bash
# The release fixture cross-links tiny images. Production acceptance inspects
# their headers just as it does those of the real compiler.
set -eu
case $1 in
--version) echo 'mehc dev'; exit ;;
clean) exit ;;
script) printf '{"files":0,"issues":[]}\n'; exit ;;
tool)
	case $3 in
	toolchain.freebsd-*) base=$MEH_PLUGIN_DIR/$3@15.1/usr; mkdir -p "$base/lib" "$base/include"; touch "$base/lib/crt1.o" "$base/include/stdio.h" ;;
	*) a=${3#toolchain.}; a=${a%-linux-musl}; base=$MEH_PLUGIN_DIR/$3@1.2.5-r13; mkdir -p "$base/usr/lib" "$base/lib"; touch "$base/usr/lib/Scrt1.o" "$base/lib/ld-musl-$a.so.1" ;;
	esac
	exit ;;
esac
action=$1 root=$2; shift 2
while [ "$#" -gt 0 ]; do
	case $1 in -T) platform=$2; shift ;; -o) output=$2; shift ;; esac
	shift
done
if [ "$action" = build ]; then
	case $root in
	*/scripts/releasing) cp "$RELEASE_FIXTURE/bin/check-release" "$output" ;;
	*generate-reference.meh) printf '#!/bin/sh\nmkdir -p "$2"\ncp "$1/runtime/reference.txt" "$2/index.md"\nprintf "{}\\n" >"$2/stdlib.json"\n' > "$output" ;;
	*) cp "$0" "$output" ;;
	esac
	chmod +x "$output"; exit
fi
tag=$("$root/scripts/source-version.sh" "$root")
system=${platform%/*}; arch=${platform#*/}
case $platform in aarch64-unknown-linux-musl) system=linux; arch=arm64 ;; x86_64-unknown-linux-musl) system=linux; arch=x86_64 ;; esac
target=$system-$arch
images=$root/build/$target-fixture/auto
stage=$(mktemp -d "$TMPDIR/fixture-cc.XXXXXX"); trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage/meh/bin" "$stage/meh/lib" "$images" "$root/dist"
cp -R "$root/stdlib" "$root/docs" "$stage/meh/"
printf '{"name":"grimdork.net/stdlib/runtime","latest":"%s"}\n' "$tag" >"$stage/meh/stdlib/runtime/manifest.json"
cd "$stage"
cat >test.c <<SRC
struct identity { unsigned long long length; char text[sizeof("$tag")]; };
const struct identity version = {sizeof("$tag") - 1, "$tag"};
int main(void) { return version.text[0]; }
SRC
exe=app; suffix=
case $system in
darwin)
	xcrun clang -arch "$arch" -mmacosx-version-min=15.0 test.c -o app
	xcrun clang -arch "$arch" -mmacosx-version-min=15.0 -dynamiclib test.c -o library
	ext=dylib ;;
linux|freebsd)
	cpu=$arch; [ "$cpu" != arm64 ] || cpu=aarch64
	clang -target "$cpu-unknown-$system" -fPIC -c test.c -o test.o
	interp=/lib/ld-musl-$cpu.so.1
	[ "$system" != freebsd ] || interp=/libexec/ld-elf.so.1
	ld.lld -pie -e main --dynamic-linker "$interp" test.o -o app
	ld.lld -shared test.o -o library
	ext=so ;;
windows)
	clang -target x86_64-windows-msvc -c test.c -o test.obj
	lld-link /entry:main /subsystem:console /nodefaultlib /out:app.exe test.obj
	lld-link /dll /noentry /nodefaultlib /export:main /out:meh_std.dll /implib:meh_std.lib test.obj
	for stem in meh_runtime meh_std; do for ext in dll lib; do cp "meh_std.$ext" "meh/bin/$stem.$ext"; cp "meh_std.$ext" "$images/$stem.$ext"; done; done
	exe=app.exe; suffix=.exe ;;
esac
if [ "$system" != windows ]; then
	for stem in libmeh_runtime libmeh_std; do cp library "meh/lib/$stem.$ext"; cp library "$images/$stem.$ext"; done
fi
for tool in mehc meh-tools mob mld mehdoc mehdep mehloc mehlange mehprof; do install -m755 "$exe" "meh/bin/$tool$suffix"; done
base="$root/dist/meh-${tag#v}-$target"
if [ "$system" = windows ]; then zip -qr "$base.zip" meh; else COPYFILE_DISABLE=1 tar -czf "$base.tgz" meh; fi
