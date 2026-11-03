#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: macho_link_fixups_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
tmp=$(mktemp -d /tmp/meh-macho-link-fixups.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Mach-O linker fixup artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
. "$root/tests/object/source_groups.sh"
source_macho_link_fixups=$(object_test_source "$root/tests/object/macho_link_fixups.meh" "$tmp/source-macho_link_fixups")
cat > "$tmp/input.s" <<'EOF'
.section __TEXT,__text,regular,pure_instructions
.p2align 2
.globl _branch, _page, _offset, _load, _page_plus, _offset_plus, _page_minus
_branch: bl _callee
_page: adrp x9, _value@PAGE
_offset: add x9, x9, _value@PAGEOFF
_load: ldr x9, [x9, _value@PAGEOFF]
_page_plus: adrp x0, _value@PAGE+4104
_offset_plus: add x0, x0, _value@PAGEOFF+4104
_page_minus: adrp x0, _value@PAGE-8
.subsections_via_symbols
EOF
cat > "$tmp/provider.s" <<'EOF'
.section __TEXT,__text,regular,pure_instructions
.globl _callee
_callee: ret
.section __DATA,__data
.p2align 3
.globl _value
_value: .quad 1
EOF
/usr/bin/clang -target arm64-apple-macos11 -c "$tmp/input.s" -o "$tmp/input.o"
/usr/bin/clang -target arm64-apple-macos11 -c "$tmp/provider.s" -o "$tmp/provider.o"
# Current Apple and LLVM assemblers sign-extend the negative ADDEND over the
# relocation flags. Repair that one fixture record before testing Apple ld.
ruby - "$tmp/input.o" <<'RUBY'
path = ARGV.fetch(0)
bytes = File.binread(path)
at = 32
found = false
bytes.unpack1('@16V').times do
  cmd, size = bytes.byteslice(at, 8).unpack('V2')
  if cmd == 0x19
    bytes.unpack1("@#{at + 64}V").times do |i|
      section = at + 72 + i * 80
      next unless bytes.byteslice(section, 16).split("\0", 2).first == '__text'
      offset, count = bytes.byteslice(section + 56, 8).unpack('V2')
      count.times do |j|
        record = offset + j * 8
        address, flags = bytes.byteslice(record, 8).unpack('V2')
        next unless address == 24 && [0xfffffff8, 0xa4fffff8].include?(flags)
        bytes[record + 4, 4] = [0xa4fffff8].pack('V')
        found = true
      end
    end
  end
  at += size
end
raise 'negative ADDEND fixture record missing' unless found
File.binwrite(path, bytes)
RUBY
/usr/bin/clang -dynamiclib "$tmp/input.o" "$tmp/provider.o" -Wl,-install_name,@rpath/libfixups.dylib -o "$tmp/linked.dylib"
# Extract actual instruction bytes and symbol addresses from the independently
# assembled object and Apple-linked image, without relying on disassembler text.
ruby - "$tmp/input.o" "$tmp/linked.dylib" > "$tmp/cases" <<'RUBY'
def read_image(path)
  bytes = File.binread(path)
  commands = bytes.unpack1('@16V')
  at = 32
  text = nil
  commands.times do
    cmd, size = bytes.byteslice(at, 8).unpack('V2')
    if cmd == 0x19
      count = bytes.unpack1("@#{at + 64}V")
      count.times do |i|
        section = at + 72 + i * 80
        name = bytes.byteslice(section, 16).split("\0", 2).first
        segment = bytes.byteslice(section + 16, 16).split("\0", 2).first
        next unless name == '__text' && (segment == '__TEXT' || segment.empty?)
        text = [bytes.unpack1("@#{section + 32}Q<"), bytes.unpack1("@#{section + 48}V")]
      end
    end
    at += size
  end
  raise "no text section in #{path}" unless text
  symbols = {}
  IO.popen(['/usr/bin/nm', '-n', path], &:read).each_line do |line|
    m = line.match(/\A([0-9a-fA-F]+)\s+\S\s+(\S+)/)
    symbols[m[2]] = m[1].to_i(16) if m
  end
  [bytes, text, symbols]
end
source = read_image(ARGV[0])
linked = read_image(ARGV[1])
cases = [['_branch', '_callee', 2, 0], ['_page', '_value', 3, 0],
         ['_offset', '_value', 4, 0], ['_load', '_value', 4, 0],
         ['_page_plus', '_value', 3, 4104], ['_offset_plus', '_value', 4, 4104],
         ['_page_minus', '_value', 3, -8]]
cases.each do |label, target, kind, addend|
  words = [source, linked].map do |bytes, (address, offset), symbols|
    position = offset + symbols.fetch(label) - address
    bytes.unpack1("@#{position}V")
  end
  puts [kind, linked[2].fetch(label), linked[2].fetch(target), *words, addend].join(' ')
end
RUBY
export MEH_CACHE_DIR="$tmp/cache" MEH_MACHO_LINK_FIXUPS="$tmp/cases"
for backend in '' llvm; do
	MEH_BACKEND="$backend" "$compiler" test "$source_macho_link_fixups" --stdlib "$root/stdlib" --static-runtime --static-stdlib --workers 1 --timeout 60
done
