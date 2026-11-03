#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: macho_link_data_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
tmp=$(mktemp -d /tmp/meh-macho-link-data.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Mach-O linker data artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
. "$root/tests/object/source_groups.sh"
source_macho_link_data=$(object_test_source "$root/tests/object/macho_link_data.meh" "$tmp/source-macho_link_data")
cat > "$tmp/input.s" <<'EOF'
.section __TEXT,__text,regular,pure_instructions
.globl _anchor
_anchor: ret
.section __DATA,__data
.p2align 3
.globl _ptr64, _diff64, _diff32, _neg32, _got_relative
_ptr64: .quad _target+8
_diff64: .quad _target-_anchor+4
_diff32: .long _target-_anchor+4
_neg32: .long _anchor-_target-4
_got_relative: .long _target@GOT-.+4
EOF
cat > "$tmp/provider.s" <<'EOF'
.section __DATA,__data
.p2align 3
.globl _target
_target: .quad 42
EOF
/usr/bin/clang -target arm64-apple-macos11 -c "$tmp/input.s" -o "$tmp/input.o"
/usr/bin/clang -target arm64-apple-macos11 -c "$tmp/provider.s" -o "$tmp/provider.o"
/usr/bin/clang -dynamiclib "$tmp/input.o" "$tmp/provider.o" -Wl,-no_fixup_chains -Wl,-install_name,@rpath/libdata.dylib -o "$tmp/linked.dylib"
cat > "$tmp/overflow-ref.s" <<'EOF'
.section __DATA,__data
.globl _overflow_diff
_overflow_diff: .long _big-_small
EOF
cat > "$tmp/overflow-def.s" <<'EOF'
.globl _big, _small
_big = 0x100000000
_small = 0
EOF
/usr/bin/clang -target arm64-apple-macos11 -c "$tmp/overflow-ref.s" -o "$tmp/overflow-ref.o"
/usr/bin/clang -target arm64-apple-macos11 -c "$tmp/overflow-def.s" -o "$tmp/overflow-def.o"
/usr/bin/clang -dynamiclib "$tmp/overflow-ref.o" "$tmp/overflow-def.o" -Wl,-no_fixup_chains -o "$tmp/overflow.dylib"
/usr/bin/otool -s __DATA __data "$tmp/overflow.dylib" | grep -q '[[:space:]]00000000[[:space:]]*$' || { echo 'Apple ld changed 32-bit subtractor overflow behaviour' >&2; exit 1; }
# Extract original fields, Apple-linked fields, and symbol/slot addresses.
ruby - "$tmp/input.o" "$tmp/linked.dylib" > "$tmp/cases" <<'RUBY'
def image(path)
  bytes = File.binread(path)
  sections = {}
  at = 32
  bytes.unpack1('@16V').times do
    cmd, size = bytes.byteslice(at, 8).unpack('V2')
    if cmd == 0x19
      bytes.unpack1("@#{at + 64}V").times do |i|
        section = at + 72 + i * 80
        name = bytes.byteslice(section, 16).split("\0", 2).first
        sections[name] = [bytes.unpack1("@#{section + 32}Q<"), bytes.unpack1("@#{section + 48}V")]
      end
    end
    at += size
  end
  symbols = {}
  IO.popen(['/usr/bin/nm', '-n', path], &:read).each_line do |line|
    m = line.match(/\A([0-9a-fA-F]+)\s+\S\s+(\S+)/)
    symbols[m[2]] = m[1].to_i(16) if m
  end
  [bytes, sections, symbols]
end
source = image(ARGV[0])
linked = image(ARGV[1])
cases = [['_ptr64', 0, 3, '_target', nil], ['_diff64', 1, 3, '_anchor', '_target'],
         ['_diff32', 1, 2, '_anchor', '_target'], ['_neg32', 1, 2, '_target', '_anchor'],
         ['_got_relative', 7, 2, :got, nil]]
cases.each do |label, kind, width, target, second|
  fields = [source, linked].map do |bytes, sections, symbols|
    base, offset = sections.fetch('__data')
    pos = offset + symbols.fetch(label) - base
    bytes.unpack1("@#{pos}#{width == 3 ? 'Q<' : 'V'}")
  end
  target_address = target == :got ? linked[1].fetch('__got')[0] : linked[2].fetch(target)
  second_address = second ? linked[2].fetch(second) : 0
  input_offset = source[2].fetch(label) - source[1].fetch('__data')[0]
  puts [kind, width, fields[0], linked[2].fetch(label), target_address, second_address, fields[1], input_offset].join(' ')
end
RUBY
export MEH_CACHE_DIR="$tmp/cache" MEH_MACHO_LINK_DATA="$tmp/cases" MEH_MACHO_LINK_OBJECT="$tmp/input.o" MEH_MACHO_LINK_PROVIDER="$tmp/provider.o"
for backend in '' llvm; do
	MEH_BACKEND="$backend" "$compiler" test "$source_macho_link_data" --stdlib "$root/stdlib" --static-runtime --static-stdlib --workers 1 --timeout 60
done
