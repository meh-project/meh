#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: macho_dyld_info_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
tmp=$(mktemp -d /tmp/meh-macho-dyld-info.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Mach-O dyld info artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
. "$root/tests/object/source_groups.sh"
source_macho_dyld_info=$(object_test_source "$root/tests/object/macho_dyld_info.meh" "$tmp/source-macho_dyld_info")
cat > "$tmp/fixture.s" <<'EOF'
.section __DATA,__data
.p2align 3
.globl _rebased, _imported, _weakref, _plus, _minus, _local
.weak_reference _weak_external
_rebased: .quad _local
_imported: .quad _getpid
_weakref: .quad _weak_external
_plus: .quad _getpid+4
_minus: .quad _getpid-4
_local: .quad 42
EOF
/usr/bin/clang -target arm64-apple-macos11 -c "$tmp/fixture.s" -o "$tmp/fixture.o"
/usr/bin/clang -dynamiclib "$tmp/fixture.o" -Wl,-undefined,dynamic_lookup -Wl,-no_fixup_chains -Wl,-no_adhoc_codesign -o "$tmp/original.dylib"
cat > "$tmp/probe.c" <<'EOF'
#include <dlfcn.h>
#include <stdint.h>
#include <stdio.h>
int main(int argc, char **argv) {
  if (argc != 2) return 1;
  void *handle = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
  if (!handle) { fprintf(stderr, "%s\n", dlerror()); return 2; }
  uintptr_t *rebased = dlsym(handle, "rebased"), *imported = dlsym(handle, "imported");
  uintptr_t *weak = dlsym(handle, "weakref"), *plus = dlsym(handle, "plus");
  uintptr_t *minus = dlsym(handle, "minus"), *local = dlsym(handle, "local");
  if (!rebased || !imported || !weak || !plus || !minus || !local ||
      *rebased != (uintptr_t)local || !*imported || *weak ||
      *plus != *imported + 4 || *minus != *imported - 4) return 3;
  return dlclose(handle) != 0;
}
EOF
/usr/bin/clang "$tmp/probe.c" -o "$tmp/probe"
export MEH_CACHE_DIR="$tmp/cache" MEH_DYLD_INFO_DIR="$tmp"
for backend in '' llvm; do
	MEH_BACKEND="$backend" "$compiler" test "$source_macho_dyld_info" --stdlib "$root/stdlib" --static-runtime --static-stdlib --workers 1 --timeout 60
	# Replace only dyld opcode streams in an Apple-linked, unsigned image.
	# Keeping its existing payload allows dyld_info to validate our streams
	# independently and compare their fixup semantics with Apple ld.
	ruby - "$tmp" <<'RUBY'
dir = ARGV.fetch(0)
bytes = File.binread("#{dir}/original.dylib")
segments = []
info = nil
linkedit = nil
at = 32
bytes.unpack1('@16V').times do
  cmd, size = bytes.byteslice(at, 8).unpack('V2')
  raise 'unexpected code signature' if cmd == 0x1d
  if cmd == 0x19
    name = bytes.byteslice(at + 8, 16).split("\0", 2).first
    segments << name
    linkedit = at if name == '__LINKEDIT'
  end
  info = at if cmd == 0x80000022
  at += size
end
raise 'unexpected segment or dyld command' unless info && linkedit && segments[1] == '__DATA'
bytes << "\0" * ((8 - bytes.bytesize % 8) % 8)
rebase = File.binread("#{dir}/rebase.bin")
bind = File.binread("#{dir}/bind.bin")
rebase_offset = bytes.bytesize
bytes << rebase
bytes << "\0" * ((8 - bytes.bytesize % 8) % 8)
bind_offset = bytes.bytesize
bytes << bind
bytes[info + 8, 16] = [rebase_offset, rebase.bytesize, bind_offset, bind.bytesize].pack('V4')
file_offset = bytes.unpack1("@#{linkedit + 40}Q<")
file_size = bytes.bytesize - file_offset
vm_size = (file_size + 16383) & ~16383
bytes[linkedit + 32, 8] = [vm_size].pack('Q<')
bytes[linkedit + 48, 8] = [file_size].pack('Q<')
File.binwrite("#{dir}/patched.dylib", bytes)
RUBY
	xcrun dyld_info -validate_only "$tmp/patched.dylib" > "$tmp/validation.log" 2>&1 || { cat "$tmp/validation.log" >&2; exit 1; }
	for image in original patched; do
		xcrun dyld_info -fixups "$tmp/$image.dylib" | awk '$1 == "__DATA" && $2 == "__data"' | LC_ALL=C sort > "$tmp/$image.fixups"
	done
	[ "$(wc -l < "$tmp/original.fixups" | tr -d ' ')" = 5 ] || { echo 'Apple fixture has unexpected fixup count' >&2; exit 1; }
	diff -u "$tmp/original.fixups" "$tmp/patched.fixups"
	/usr/bin/codesign -s - -f "$tmp/patched.dylib"
	"$tmp/probe" "$tmp/patched.dylib" || { echo 'dyld failed to apply generated fixups' >&2; exit 1; }
done
