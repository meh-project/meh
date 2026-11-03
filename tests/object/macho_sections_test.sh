#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: macho_sections_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
tmp=$(mktemp -d /tmp/meh-macho-sections.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Mach-O section layout artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
. "$root/tests/object/source_groups.sh"
source_macho_sections=$(object_test_source "$root/tests/object/macho_sections.meh" "$tmp/source-macho_sections")
cat > "$tmp/a.s" <<'EOF'
.section __TEXT,__stuff,regular,pure_instructions
.globl _a
_a: .long 1
EOF
cat > "$tmp/b.s" <<'EOF'
.section __TEXT,__stuff,regular
.p2align 4
.globl _b
_b: .long 2
EOF
cat > "$tmp/z.s" <<'EOF'
.zerofill __DATA,__mixed,_z,8,3
EOF
cat > "$tmp/d.s" <<'EOF'
.section __DATA,__mixed
.globl _d
_d: .quad 42
EOF
for name in a b z d; do /usr/bin/clang -target arm64-apple-macos11 -c "$tmp/$name.s" -o "$tmp/$name.o"; done
/usr/bin/clang -dynamiclib "$tmp/a.o" "$tmp/b.o" -o "$tmp/ab.dylib"
/usr/bin/clang -dynamiclib "$tmp/b.o" "$tmp/a.o" -o "$tmp/ba.dylib"
for order in zd dz; do
	if [ "$order" = zd ]; then first=z; second=d; else first=d; second=z; fi
	/usr/bin/clang -dynamiclib "$tmp/$first.o" "$tmp/$second.o" -o "$tmp/$order.dylib" 2> "$tmp/$order.log"
	grep -q 'conflicting zerofill flag' "$tmp/$order.log" || { echo 'Apple ld omitted the section-type conflict warning' >&2; exit 1; }
done
ruby - "$tmp/ab.dylib" "$tmp/ba.dylib" > "$tmp/expected" <<'RUBY'
ARGV.each do |path|
  bytes = File.binread(path)
  at = 32
  section = nil
  bytes.unpack1('@16V').times do
    cmd, size = bytes.byteslice(at, 8).unpack('V2')
    if cmd == 0x19
      bytes.unpack1("@#{at + 64}V").times do |i|
        offset = at + 72 + i * 80
        next unless bytes.byteslice(offset, 16).split("\0", 2).first == '__stuff'
        section = [bytes.unpack1("@#{offset + 32}Q<"), bytes.unpack1("@#{offset + 40}Q<"),
                   bytes.unpack1("@#{offset + 52}V"), bytes.unpack1("@#{offset + 64}V")]
      end
    end
    at += size
  end
  raise 'linked section missing' unless section
  symbols = {}
  IO.popen(['/usr/bin/nm', '-n', path], &:read).each_line do |line|
    m = line.match(/\A([0-9a-fA-F]+)\s+\S\s+(\S+)/)
    symbols[m[2]] = m[1].to_i(16) if m
  end
  puts [section[1], section[2], section[3], symbols.fetch('_a') - section[0], symbols.fetch('_b') - section[0]].join(' ')
end
RUBY
export MEH_CACHE_DIR="$tmp/cache" MEH_MACHO_SECTION_DIR="$tmp"
for backend in '' llvm; do
	MEH_BACKEND="$backend" "$compiler" test "$source_macho_sections" --stdlib "$root/stdlib" --static-runtime --static-stdlib --workers 1 --timeout 60
done
