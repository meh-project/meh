#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: macho_dylib_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
tmp=$(mktemp -d /tmp/meh-macho-dylib.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Mach-O dylib test artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
. "$root/tests/object/source_groups.sh"
source_macho_dylib=$(object_test_source "$root/tests/object/macho_dylib.meh" "$tmp/source-macho_dylib")
cat > "$tmp/dep.c" <<'C'
int provided(void) { return 9; }
__attribute__((weak)) int weak_provided(void) { return 5; }
__attribute__((visibility("hidden"))) int hidden(void) { return 2; }
C
cat > "$tmp/root.c" <<'C'
int root(void) { return 1; }
C
cat > "$tmp/weak.c" <<'C'
__attribute__((weak)) int provided(void) { return 3; }
C
cat > "$tmp/main.c" <<'C'
extern int provided(void); int main(void) { return provided(); }
C
/usr/bin/clang -dynamiclib "$tmp/dep.c" -Wl,-install_name,@rpath/libdep.dylib -Wl,-current_version,2.3 -Wl,-compatibility_version,1.0 -o "$tmp/libdep.dylib"
/usr/bin/clang -dynamiclib "$tmp/weak.c" -Wl,-install_name,@rpath/libweak.dylib -o "$tmp/libweak.dylib"
/usr/bin/clang -dynamiclib "$tmp/weak.c" -Wl,-install_name,@rpath/libweakroot.dylib -Wl,-reexport_library,"$tmp/libdep.dylib" -o "$tmp/libweakroot.dylib"
/usr/bin/clang -dynamiclib "$tmp/root.c" -Wl,-install_name,@rpath/libroot.dylib -Wl,-reexport_library,"$tmp/libdep.dylib" -o "$tmp/libroot.dylib"
/usr/bin/clang "$tmp/main.c" "$tmp/libroot.dylib" -L"$tmp" -Wl,-rpath,"$tmp" -o "$tmp/control"
/usr/bin/nm -m "$tmp/control" | grep -q '_provided (from libroot)' || { echo 'Apple ld used unexpected re-export binding' >&2; exit 1; }
/usr/bin/clang "$tmp/main.c" "$tmp/libweak.dylib" "$tmp/libdep.dylib" -o "$tmp/weak-first"
/usr/bin/nm -m "$tmp/weak-first" | grep -q '_provided (from libdep)' || { echo 'Apple ld failed to prefer a strong dylib export' >&2; exit 1; }
/usr/bin/clang "$tmp/main.c" "$tmp/libweakroot.dylib" -L"$tmp" -o "$tmp/weak-root"
/usr/bin/nm -m "$tmp/weak-root" | grep -q '_provided (from libweakroot)' || { echo 'Apple ld failed to prefer a re-exported strong symbol' >&2; exit 1; }
/usr/bin/clang -dynamiclib "$tmp/dep.c" -Wl,-install_name,@rpath/libfallback.dylib -o "$tmp/libfallback.dylib"
mv "$tmp/libdep.dylib" "$tmp/libdep.hidden"
/usr/bin/clang "$tmp/main.c" "$tmp/libroot.dylib" "$tmp/libfallback.dylib" -L"$tmp" -o "$tmp/missing-fallback" 2> "$tmp/missing.log"
mv "$tmp/libdep.hidden" "$tmp/libdep.dylib"
grep -q 'ignoring missing indirect library' "$tmp/missing.log" || { echo 'Apple ld omitted the missing re-export warning' >&2; exit 1; }
/usr/bin/nm -m "$tmp/missing-fallback" | grep -q '_provided (from libfallback)' || { echo 'Apple ld did not use the later dylib' >&2; exit 1; }
cat > "$tmp/duplicate.tbd" <<'EOF'
--- !tapi-tbd
tbd-version: 4
targets: [ arm64-macos ]
install-name: /usr/lib/libdup.dylib
exports:
  - targets: [ arm64-macos ]
    weak-symbols: [ _provided ]
    symbols: [ _provided ]
...
EOF
/usr/bin/clang "$tmp/main.c" "$tmp/duplicate.tbd" -o "$tmp/duplicate"
/usr/bin/nm -m "$tmp/duplicate" | grep -q '_provided (from libdup)' || { echo 'Apple ld failed to prefer the strong duplicate export' >&2; exit 1; }
cat > "$tmp/duplicate-groups.tbd" <<'EOF'
--- !tapi-tbd
tbd-version: 4
targets: [ arm64-macos ]
install-name: /usr/lib/libdup-groups.dylib
exports:
  - targets: [ arm64-macos ]
    weak-symbols: [ _provided ]
  - targets: [ arm64-macos ]
    symbols: [ _provided ]
...
EOF
/usr/bin/clang "$tmp/main.c" "$tmp/duplicate-groups.tbd" -o "$tmp/duplicate-groups"
xcrun dyld_info -imports "$tmp/duplicate-groups" | grep -q '_provided  (from <weak-def-coalesce>)' || { echo 'Apple ld ignored duplicate export group order' >&2; exit 1; }
cat > "$tmp/previous-root.tbd" <<'EOF'
--- !tapi-tbd
tbd-version: 4
targets: [ arm64-macos ]
install-name: /usr/lib/libparent.dylib
reexported-libraries:
  - targets: [ arm64-macos ]
    libraries: [ /usr/lib/libnew.dylib ]
--- !tapi-tbd
tbd-version: 4
targets: [ arm64-macos ]
install-name: /usr/lib/libnew.dylib
exports:
  - targets: [ arm64-macos ]
    symbols: [ '$ld$previous$/usr/lib/libold.dylib$1.2$1$12.0$14.0$_provided$', _provided ]
...
EOF
/usr/bin/clang -target arm64-apple-macos12.0 "$tmp/main.c" "$tmp/previous-root.tbd" -o "$tmp/previous-root"
/usr/bin/nm -m "$tmp/previous-root" | grep -q '_provided (from libold)' || { echo 'Apple ld failed to redirect a re-export to its previous library' >&2; exit 1; }
status=0; "$tmp/control" || status=$?; [ "$status" = 9 ] || { echo 'Apple ld re-export control failed' >&2; exit 1; }
# A small independent fixture exercises per-symbol re-exports, which are not
# necessarily emitted when the linker re-exports a whole library.
ruby - "$tmp" <<'RUBY'
dir = ARGV.fetch(0)
def dylib_command(kind, name)
  path = name.b + "\0"
  size = (24 + path.bytesize + 7) & ~7
  [kind, size, 24, 0, 0, 0].pack('V*') + path.ljust(size - 24, "\0")
end
identity = dylib_command(13, '@rpath/synthetic.dylib')
dependency = dylib_command(12, '@rpath/libdep.dylib')
offset = 32 + identity.bytesize + dependency.bytesize + 48
header = [0xfeedfacf, 0x100000c, 0, 6, 3, offset - 32, 0, 0].pack('V*')
[1, 2].each do |ordinal|
  trie = [0, 1].pack('C*') + "_alias\0" + [10, 10, 8, ordinal].pack('C*') + "_target\0" + "\0"
  info = ([0x80000022, 48] + [0] * 8 + [offset, trie.bytesize]).pack('V*')
  File.binwrite("#{dir}/synthetic#{ordinal}.dylib", header + identity + dependency + info + trie)
end
def uleb(value)
  out = ''.b
  loop do
    part = value & 127
    value >>= 7
    out << (value.zero? ? part : part | 128)
    break if value.zero?
  end
  out
end
def value_trie(payload)
  [0, 1].pack('C*') + "_value\0" + [10].pack('C') + uleb(payload.bytesize) + payload + "\0"
end
def image_with_trie(header, identity, dependency, offset, trie)
  info = ([0x80000022, 48] + [0] * 8 + [offset, trie.bytesize]).pack('V*')
  header + identity + dependency + info + trie
end
[0, 127, 128, (1 << 63) - 1, 1 << 63, (1 << 64) - 1].each_with_index do |value, index|
  trie = value_trie(uleb(2) + uleb(value))
  File.binwrite("#{dir}/value#{index}.dylib", image_with_trie(header, identity, dependency, offset, trie))
end
resolver = value_trie(uleb(16) + uleb(7) + uleb((1 << 64) - 1))
File.binwrite("#{dir}/resolver.dylib", image_with_trie(header, identity, dependency, offset, resolver))
[0, 1, 4, 5].each do |flags|
  File.binwrite("#{dir}/kind#{flags}.dylib", image_with_trie(header, identity, dependency, offset, value_trie(uleb(flags) + uleb(7))))
end
same_name = value_trie(uleb(8) + uleb(1) + "\0")
File.binwrite("#{dir}/same-name.dylib", image_with_trie(header, identity, dependency, offset, same_name))
[3, 9, 17, 24, 32].each do |flags|
  payload = uleb(flags) + uleb(1)
  payload += "\0" if (flags & 8) != 0
  payload += uleb(2) if (flags & 16) != 0 && (flags & 8) == 0
  File.binwrite("#{dir}/bad-kind#{flags}.dylib", image_with_trie(header, identity, dependency, offset, value_trie(payload)))
end
{
  'cycle' => [0, 1].pack('C*') + "_cycle\0" + "\0",
  'child' => [0, 1].pack('C*') + "_value\0" + uleb(1000)
}.each do |name, trie|
  File.binwrite("#{dir}/bad-trie-#{name}.dylib", image_with_trie(header, identity, dependency, offset, trie))
end
{
  'overflow' => uleb(2) + "\xff".b * 9 + "\x02",
  'continued' => uleb(2) + "\x80".b * 10,
  'truncated' => uleb(2) + "\x80".b,
  'flags' => uleb(1 << 63) + uleb(0)
}.each do |name, payload|
  File.binwrite("#{dir}/bad-value-#{name}.dylib", image_with_trie(header, identity, dependency, offset, value_trie(payload)))
end
RUBY
export MEH_CACHE_DIR="$tmp/cache" MEH_MACHO_DYLIB_DIR="$tmp" MEH_TAPI_SDK="$(xcrun --sdk macosx --show-sdk-path)"
for backend in '' llvm; do
	MEH_BACKEND="$backend" "$compiler" test "$source_macho_dylib" --stdlib "$root/stdlib" --static-runtime --static-stdlib --workers 1 --timeout 30
done
