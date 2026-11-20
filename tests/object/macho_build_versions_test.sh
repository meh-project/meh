#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?fresh compiler required}; stdlib=${2:?frozen standard library required}; receipts=${3:-}
case "$(uname -s):$(uname -m)" in Darwin:arm64) ;; *) exit 0 ;; esac
tmp=$(mktemp -d /tmp/meh-macho-build-versions.XXXXXX)
cleanup() {
	status=$?
	if [ -n "$receipts" ]; then mkdir -p "$receipts"; for file in "$tmp"/*.log "$tmp"/*.sha256; do [ ! -f "$file" ] || cp "$file" "$receipts/"; done; fi
	if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Mach-O build-version artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run() { if ! "$@" > "$tmp/command.log" 2>&1; then cat "$tmp/command.log" >&2; exit 1; fi; }
resource=$(/usr/bin/clang -print-resource-dir)
sdk=$(/usr/bin/xcrun --sdk macosx --show-sdk-path)
run /usr/bin/lipo "$resource/lib/darwin/libclang_rt.osx.a" -thin arm64 -output "$tmp/runtime.a"
/usr/bin/ar -p "$tmp/runtime.a" comparetf2.c.o > "$tmp/apple-archive-member.o"
cat > "$tmp/main.s" <<'ASM'
.build_version macos, 11, 0
.text
.globl _main
_main:
 mov w0, #0
 ret
ASM
run /usr/bin/clang -target arm64-apple-macos11 -c "$tmp/main.s" -o "$tmp/main.o"
ruby - "$tmp" <<'RUBY'
dir=ARGV.fetch(0)
data=File.binread("#{dir}/apple-archive-member.o")
at=32; versions=[]
data.byteslice(16,4).unpack1('V').times do
	size=data.byteslice(at+4,4).unpack1('V')
	versions << [at,size,data.byteslice(at,size)] if data.byteslice(at,4).unpack1('V')==0x32
	at+=size
end
raise 'Apple archive fixture must contain macOS and MacCatalyst records' unless versions.map { |_,_,command| command.byteslice(8,4).unpack1('V') }==[1,6]
reversed=data.dup
reversed[versions[0][0],versions[0][1]]=versions[1][2]
reversed[versions[1][0],versions[1][1]]=versions[0][2]
File.binwrite("#{dir}/reversed.o",reversed)
{ 'newer'=>[versions[0][0]+12,16<<16], 'duplicate'=>[versions[1][0]+8,1],
  'bad-tools'=>[versions[1][0]+20,1], 'wrong-target'=>[versions[0][0]+8,2] }.each do |name,(offset,value)|
	mutated=data.dup; mutated[offset,4]=[value].pack('V'); File.binwrite("#{dir}/#{name}.o",mutated)
end
RUBY
for name in apple-archive-member reversed; do
	/usr/bin/ld -r -arch arm64 -platform_version macos 11.0 27.0 "$tmp/main.o" "$tmp/$name.o" -o "$tmp/apple-$name.o" > "$tmp/apple-$name.log" 2>&1 || { cat "$tmp/apple-$name.log" >&2; exit 1; }
done
/usr/bin/ld -r -arch arm64 -platform_version macos 11.0 27.0 "$tmp/main.o" "$tmp/newer.o" -o "$tmp/apple-newer.o" > "$tmp/apple-newer.log" 2>&1
grep -Fq 'built for newer' "$tmp/apple-newer.log"
if /usr/bin/ld -r -arch arm64 -fatal_warnings -platform_version macos 11.0 27.0 "$tmp/main.o" "$tmp/newer.o" -o "$tmp/apple-fatal.o" > "$tmp/apple-fatal.log" 2>&1; then exit 1; fi
grep -Fq 'fatal warning(s)' "$tmp/apple-fatal.log"
if /usr/bin/ld -r -arch arm64 -platform_version macos 11.0 27.0 "$tmp/main.o" "$tmp/wrong-target.o" -o "$tmp/apple-wrong-target.o" > "$tmp/apple-wrong-target.log" 2>&1; then exit 1; fi
grep -Eq 'built for|incompatible platforms' "$tmp/apple-wrong-target.log"
run /usr/bin/ar rcs "$tmp/newer.a" "$tmp/newer.o"
mkdir "$tmp/unit"
cp -RL "$stdlib" "$tmp/stdlib"
for module in object macho macholink; do rm -rf "$tmp/stdlib/$module"; cp -RL "$root/stdlib/$module" "$tmp/stdlib/$module"; done
cp "$root/tests/object/macho_build_versions.meh" "$tmp/unit/main.meh"
for file in darwin.meh darwin_output.meh; do
	sed 's/^@mod mld$/@mod main/' "$root/tools/mld/$file" > "$tmp/unit/$file"
done
find "$tmp/unit" "$tmp/stdlib" "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$tmp"/*.o "$tmp"/*.a "$tmp"/*.s >> "$tmp/frozen.sha256"
shasum -a 256 "$compiler" "$0" "$root/tests/object/macho_build_versions.meh" \
	"$root/tools/mld/darwin.meh" "$root/tools/mld/darwin_output.meh" >> "$tmp/frozen.sha256"
limit=$(command -v gtimeout || command -v timeout)
MEH_BACKEND= MEH_CACHE_DIR="$tmp/cache" "$limit" -k 5 120 "$compiler" build "$tmp/unit" --stdlib "$tmp/stdlib" --runtime full --static-runtime --static-stdlib --linker=mld -o "$tmp/mld" > "$tmp/build.log" 2>&1 || { cat "$tmp/build.log" >&2; exit 1; }
MEH_BUILD_VERSION_DIR="$tmp" MEH_LEAK=1 "$limit" -k 2 30 "$tmp/mld" --unit > "$tmp/unit.log" 2>&1 || { cat "$tmp/unit.log" >&2; exit 1; }
cat "$tmp/unit.log"
grep -Fxq 'ok Mach-O platform versions (74 checks)' "$tmp/unit.log"
grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/unit.log"
for name in apple-archive-member reversed; do
	"$tmp/mld" -arch arm64 -platform_version macos 11 27 -syslibroot "$sdk" -lSystem -o "$tmp/mld-$name" "$tmp/main.o" "$tmp/$name.o" > "$tmp/mld-$name.log" 2>&1 || { cat "$tmp/mld-$name.log" >&2; exit 1; }
	[ ! -s "$tmp/mld-$name.log" ]
	"$tmp/mld-$name"
done
"$tmp/mld" -arch arm64 -platform_version macos 11 27 -syslibroot "$sdk" -lSystem -o "$tmp/mld-newer" "$tmp/main.o" "$tmp/newer.o" > "$tmp/mld-newer.log" 2>&1
[ "$(grep -Fc 'built for newer macOS' "$tmp/mld-newer.log")" = 1 ]
"$tmp/mld" -arch arm64 -platform_version macos 11 27 -syslibroot "$sdk" -lSystem -o "$tmp/mld-unused" "$tmp/main.o" "$tmp/newer.a" > "$tmp/mld-unused.log" 2>&1
[ ! -s "$tmp/mld-unused.log" ]
"$tmp/mld" -arch arm64 -platform_version macos 11 27 -syslibroot "$sdk" -lSystem -o "$tmp/mld-forced" "$tmp/main.o" -force_load "$tmp/newer.a" > "$tmp/mld-forced.log" 2>&1
[ "$(grep -Fc 'built for newer macOS' "$tmp/mld-forced.log")" = 1 ]
for name in duplicate bad-tools wrong-target; do
	if "$tmp/mld" -arch arm64 -platform_version macos 11 27 -syslibroot "$sdk" -lSystem -o "$tmp/mld-bad" "$tmp/main.o" "$tmp/$name.o" > "$tmp/mld-$name.log" 2>&1; then exit 1; fi
	[ ! -e "$tmp/mld-bad" ]
done
# Apple supports fatal warnings; mld retains its explicit supported option subset.
if "$tmp/mld" -arch arm64 -fatal_warnings -platform_version macos 11 27 -syslibroot "$sdk" -lSystem -o "$tmp/mld-fatal" "$tmp/main.o" "$tmp/newer.o" > "$tmp/mld-fatal.log" 2>&1; then exit 1; fi
grep -Fq "unsupported Darwin linker option '-fatal_warnings'" "$tmp/mld-fatal.log"
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
printf 'Mach-O platform versions: inspector, decoder, mld links and Apple controls passed\n'
