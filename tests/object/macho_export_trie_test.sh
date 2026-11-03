#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: macho_export_trie_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
tmp=$(mktemp -d /tmp/meh-macho-export-trie.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Mach-O export trie artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
. "$root/tests/object/source_groups.sh"
source_macho_export_trie=$(object_test_source "$root/tests/object/macho_export_trie.meh" "$tmp/source-macho_export_trie")
cat > "$tmp/dep.c" <<'EOF'
int provided(void) { return 9; }
EOF
cat > "$tmp/root.c" <<'EOF'
int root(void) { return 7; }
__attribute__((weak)) int weak_root(void) { return 5; }
__attribute__((visibility("hidden"))) int hidden(void) { return 2; }
EOF
/usr/bin/clang -dynamiclib "$tmp/dep.c" -Wl,-install_name,"$tmp/libdep.dylib" -o "$tmp/libdep.dylib"
/usr/bin/clang -dynamiclib "$tmp/root.c" -Wl,-install_name,@rpath/libroot.dylib -Wl,-reexport_library,"$tmp/libdep.dylib" -Wl,-no_fixup_chains -Wl,-no_adhoc_codesign -o "$tmp/root.dylib"
cat > "$tmp/probe.c" <<'EOF'
#include <dlfcn.h>
#include <stdio.h>
typedef int (*function)(void);
int main(int argc, char **argv) {
  if (argc != 2) return 1;
  void *handle = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
  if (!handle) { fprintf(stderr, "%s\n", dlerror()); return 2; }
  function root = (function)dlsym(handle, "root");
  function weak = (function)dlsym(handle, "weak_root");
  function original = (function)dlsym(handle, "provided");
  function alias = (function)dlsym(handle, "alias");
  function accent = (function)dlsym(handle, "\xC3\xA9" "clair");
  function accent2 = (function)dlsym(handle, "\xC3\xA9" "cole");
  function prefix = (function)dlsym(handle, "prefix");
  function prefix_long = (function)dlsym(handle, "prefix_extra");
  function lambda = (function)dlsym(handle, "\xCE\xBB");
  if (!root || !weak || !original || !alias || root() != 7 || weak() != 5 ||
      original() != 9 || alias != original || accent != root || accent2 != root ||
      prefix != root || prefix_long != root || lambda != root || dlsym(handle, "hidden")) return 3;
  return dlclose(handle) != 0;
}
EOF
/usr/bin/clang "$tmp/probe.c" -o "$tmp/probe"
export MEH_CACHE_DIR="$tmp/cache" MEH_MACHO_EXPORT_DIR="$tmp"
for backend in '' llvm; do
	MEH_BACKEND="$backend" "$compiler" test "$source_macho_export_trie" --stdlib "$root/stdlib" --static-runtime --static-stdlib --workers 1 --timeout 60
	# Install the generated trie into an Apple-linked image for independent
	# dyld inspection and runtime re-export lookup.
	for variant in trie large; do
	ruby - "$tmp" "$variant" <<'RUBY'
dir, variant = ARGV
bytes = File.binread("#{dir}/root.dylib")
info = nil
linkedit = nil
at = 32
bytes.unpack1('@16V').times do
  cmd, size = bytes.byteslice(at, 8).unpack('V2')
  raise 'unexpected code signature' if cmd == 0x1d
  info = at if cmd == 0x80000022
  if cmd == 0x19 && bytes.byteslice(at + 8, 16).split("\0", 2).first == '__LINKEDIT'
    linkedit = at
  end
  at += size
end
raise 'missing dyld info or linkedit' unless info && linkedit
bytes << "\0" * ((8 - bytes.bytesize % 8) % 8)
trie = File.binread("#{dir}/#{variant}.bin")
offset = bytes.bytesize
bytes << trie
bytes[info + 40, 8] = [offset, trie.bytesize].pack('V2')
file_offset = bytes.unpack1("@#{linkedit + 40}Q<")
file_size = bytes.bytesize - file_offset
bytes[linkedit + 32, 8] = [((file_size + 16383) & ~16383)].pack('Q<')
bytes[linkedit + 48, 8] = [file_size].pack('Q<')
File.binwrite("#{dir}/#{variant}.dylib", bytes)
RUBY
	done
	mv "$tmp/trie.dylib" "$tmp/patched.dylib"
	xcrun dyld_info -validate_only "$tmp/patched.dylib" > "$tmp/validation.log" 2>&1 || { cat "$tmp/validation.log" >&2; exit 1; }
	for image in root patched; do
		xcrun dyld_info -exports "$tmp/$image.dylib" | awk '$2 == "_root" || $2 == "_weak_root"' | LC_ALL=C sort > "$tmp/$image.exports"
	done
	[ "$(wc -l < "$tmp/root.exports" | tr -d ' ')" = 2 ] || { echo 'Apple fixture has unexpected exports' >&2; exit 1; }
	diff -u "$tmp/root.exports" "$tmp/patched.exports"
	xcrun dyld_info -exports "$tmp/patched.dylib" | grep -q '_alias' || { echo 'generated re-export is missing' >&2; exit 1; }
	xcrun dyld_info -exports "$tmp/large.dylib" > "$tmp/large.exports"
	ruby - "$tmp/large.exports" <<'RUBY'
seen = {}
File.foreach(ARGV.fetch(0)) do |line|
  m = line.match(/\A\s*0x([0-9a-fA-F]+)\s+_shared_prefix_function_(\d+)\s*\z/)
  next unless m
  value = m[1].to_i(16)
  index = m[2].to_i
  raise 'invalid large-trie export' if seen[index] || value != index * 4
  seen[index] = true
end
raise 'missing large-trie exports' unless seen.size == 3000
RUBY
	/usr/bin/codesign -s - -f "$tmp/patched.dylib"
	"$tmp/probe" "$tmp/patched.dylib" || { echo 'dyld failed to resolve generated exports' >&2; exit 1; }
done
