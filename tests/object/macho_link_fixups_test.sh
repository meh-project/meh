#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: macho_link_fixups_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-macho-link-fixups.XXXXXX")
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
.globl _store, _loadw, _storew, _loadsw, _loadb, _storeb
.globl _loadh, _storeh, _loadsbx, _loadsbw, _loadshx, _loadshw
_store: str x9, [x9, _value@PAGEOFF]
_loadw: ldr w9, [x9, _value@PAGEOFF]
_storew: str w9, [x9, _value@PAGEOFF]
_loadsw: ldrsw x9, [x9, _value@PAGEOFF]
_loadb: ldrb w9, [x9, _value@PAGEOFF]
_storeb: strb w9, [x9, _value@PAGEOFF]
_loadh: ldrh w9, [x9, _value@PAGEOFF]
_storeh: strh w9, [x9, _value@PAGEOFF]
_loadsbx: ldrsb x9, [x9, _value@PAGEOFF]
_loadsbw: ldrsb w9, [x9, _value@PAGEOFF]
_loadshx: ldrsh x9, [x9, _value@PAGEOFF]
_loadshw: ldrsh w9, [x9, _value@PAGEOFF]
.globl _loadvb, _storevb, _loadvh, _storevh, _loadvs, _storevs
.globl _loadvd, _storevd, _loadvq, _storevq
_loadvb: ldr b9, [x9, _wide@PAGEOFF]
_storevb: str b9, [x9, _wide@PAGEOFF]
_loadvh: ldr h9, [x9, _wide@PAGEOFF]
_storevh: str h9, [x9, _wide@PAGEOFF]
_loadvs: ldr s9, [x9, _wide@PAGEOFF]
_storevs: str s9, [x9, _wide@PAGEOFF]
_loadvd: ldr d9, [x9, _wide@PAGEOFF]
_storevd: str d9, [x9, _wide@PAGEOFF]
_loadvq: ldr q9, [x9, _wide@PAGEOFF]
_storevq: str q9, [x9, _wide@PAGEOFF]
.subsections_via_symbols
EOF
cat > "$tmp/provider.s" <<'EOF'
.section __TEXT,__text,regular,pure_instructions
.globl _callee
_callee: ret
.section __DATA,__data
.p2align 3
.globl _value
.quad 0
_value: .quad 1
.p2align 4
.quad 0, 0
.globl _wide
_wide: .quad 1, 2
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
%w[_store _loadw _storew _loadsw _loadb _storeb _loadh _storeh _loadsbx _loadsbw _loadshx _loadshw].each do |name|
  cases << [name, '_value', 4, 0]
end
%w[_loadvb _storevb _loadvh _storevh _loadvs _storevs _loadvd _storevd _loadvq _storevq].each do |name|
  cases << [name, '_wide', 4, 0]
end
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
