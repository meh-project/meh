#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: macho_segments_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
tmp=$(mktemp -d /tmp/meh-macho-segments.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Mach-O segment layout artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
. "$root/tests/object/source_groups.sh"
source_macho_segments=$(object_test_source "$root/tests/object/macho_segments.meh" "$tmp/source-macho_segments")
cat > "$tmp/regular.s" <<'EOF'
.section __TEXT,__text,regular,pure_instructions
.p2align 2
.globl _start
_start: ret
.section __DATA_CONST,__const
.p2align 4
.globl _constant
_constant: .quad 42
.section __DATA,__data
.p2align 3
.globl _variable
_variable: .quad 7
.zerofill __DATA,__bss,_huge,70000,4
EOF
cat > "$tmp/bss.s" <<'EOF'
.section __TEXT,__text,regular,pure_instructions
.globl _start
_start: ret
.zerofill __DATA,__bss,_huge,70000,4
EOF
for fixture in regular bss; do
	/usr/bin/clang -target arm64-apple-macos11 -c "$tmp/$fixture.s" -o "$tmp/$fixture.o"
	/usr/bin/clang -dynamiclib "$tmp/$fixture.o" -Wl,-no_fixup_chains -o "$tmp/$fixture.dylib"
	ruby - "$tmp/$fixture.dylib" "$tmp/$fixture.o" > "$tmp/$fixture.expected" <<'RUBY'
bytes = File.binread(ARGV.fetch(0))
segments = []
sections = []
at = 32
bytes.unpack1('@16V').times do
  cmd, size = bytes.byteslice(at, 8).unpack('V2')
  if cmd == 0x19
    name = bytes.byteslice(at + 8, 16).split("\0", 2).first
    address, virtual_size, offset, file_size = bytes.byteslice(at + 24, 32).unpack('Q<4')
    segments << [name, address, virtual_size, offset, file_size]
    bytes.unpack1("@#{at + 64}V").times do |i|
      section = at + 72 + i * 80
      section_name = bytes.byteslice(section, 16).split("\0", 2).first
      segment_name = bytes.byteslice(section + 16, 16).split("\0", 2).first
      sections << [segment_name, section_name, bytes.unpack1("@#{section + 32}Q<"), bytes.unpack1("@#{section + 48}V")]
    end
  end
  at += size
end
text = sections.find { |s| s[0] == '__TEXT' && s[1] == '__text' } or raise 'missing text section'
puts text[3]
segments.reject { |s| s[0] == '__LINKEDIT' }.each { |s| puts ['segment', *s].join(' ') }
sections.each { |s| puts ['section', *s].join(' ') }
linkedit = segments.find { |s| s[0] == '__LINKEDIT' } or raise 'missing linkedit'
puts ['next', linkedit[1], linkedit[3]].join(' ')
IO.popen(['/usr/bin/nm', '-n', ARGV[0]], &:read).each_line do |line|
  m = line.strip.match(/\A([0-9a-fA-F]+)\s+\S\s+(_(?:start|constant|variable|huge))\z/)
  puts ['symbol', m[2], m[1].to_i(16)].join(' ') if m
end
input = File.binread(ARGV[1])
at = 32
input.unpack1('@16V').times do
  cmd, size = input.byteslice(at, 8).unpack('V2')
  if cmd == 0x19
    input.unpack1("@#{at + 64}V").times do |i|
      section = at + 72 + i * 80
      name = input.byteslice(section, 16).split("\0", 2).first
      segment = input.byteslice(section + 16, 16).split("\0", 2).first
      puts ['input', segment, name, input.unpack1("@#{section + 32}Q<")].join(' ')
    end
  end
  at += size
end
RUBY
done
export MEH_CACHE_DIR="$tmp/cache" MEH_MACHO_SEGMENT_DIR="$tmp"
for backend in '' llvm; do
	MEH_BACKEND="$backend" "$compiler" test "$source_macho_segments" --stdlib "$root/stdlib" --static-runtime --static-stdlib --workers 1 --timeout 60
done
