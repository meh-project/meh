#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: macho_atoms_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-macho-atoms.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Mach-O atom artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
cat > "$tmp/body.s" <<'EOF'
.section __TEXT,__text,regular,pure_instructions
.globl _start, _live, _dead, _kept
_start: b _live
_live: ret
_dead: ret
_kept: ret
.no_dead_strip _kept
EOF
cp "$tmp/body.s" "$tmp/split.s"
printf '.subsections_via_symbols\n' >> "$tmp/split.s"
cp "$tmp/body.s" "$tmp/whole.s"
cat > "$tmp/alternate.s" <<'EOF'
.section __TEXT,__text,regular,pure_instructions
.globl _start, _live, _alternate, _dead
.alt_entry _alternate
_start: b _alternate
_live: nop
_alternate: ret
_dead: ret
.subsections_via_symbols
EOF
cat > "$tmp/reach.s" <<'EOF'
.section __TEXT,__text,regular,pure_instructions
.p2align 4
.globl _start, _dead, _kept
_start: b _other
_dead: b _missing
_kept: b _retained
.no_dead_strip _kept
.section __DATA,__data
.p2align 3
.globl _root_pointer, _dead_data
_root_pointer: .quad local_data
.no_dead_strip _root_pointer
local_data: .quad 73
_dead_data: .quad 8
.subsections_via_symbols
EOF
cat > "$tmp/target.s" <<'EOF'
.section __TEXT,__text,regular,pure_instructions
.p2align 4
.globl _other, _final, _unused, _retained
_other: b _final
_final:
 adrp x0, _root_pointer@PAGE
 ldr x0, [x0, _root_pointer@PAGEOFF]
 ldr x0, [x0]
 cmp x0, #73
 b.ne Lbad
 mov x0, #23
 b Lexit
Lbad:
 mov x0, #42
Lexit:
 mov x16, #1
 svc #0x80
_unused: ret
_retained: ret
.subsections_via_symbols
EOF
cat > "$tmp/zero.s" <<'EOF'
.section __TEXT,__text,regular,pure_instructions
.globl _start
_start: ret
.zerofill __DATA,__bss,_zero_dead0,4,6
.zerofill __DATA,__bss,_zero_dead1,4,2
.zerofill __DATA,__bss,_zero_live,4,2
.no_dead_strip _zero_live
.subsections_via_symbols
EOF
cat > "$tmp/weak-live.s" <<'EOF'
.section __TEXT,__text,regular,pure_instructions
.globl _start
_start: b _strong_function
.section __DATA,__data
.globl _weak_pointer, _weak_plus, _weak_minus
.no_dead_strip _weak_pointer
.no_dead_strip _weak_plus
.no_dead_strip _weak_minus
.weak_reference _shared_missing
_weak_pointer: .quad _shared_missing
_weak_plus: .quad _shared_missing+4
_weak_minus: .quad _shared_missing-4
.subsections_via_symbols
EOF
cat > "$tmp/strong-dead.s" <<'EOF'
.section __TEXT,__text,regular,pure_instructions
.globl _strong_function
_strong_function: ret
.section __DATA,__data
.globl _strong_pointer
_strong_pointer: .quad _shared_missing
.subsections_via_symbols
EOF
for name in split whole alternate reach target zero weak-live strong-dead; do /usr/bin/clang -target arm64-apple-macos11 -c "$tmp/$name.s" -o "$tmp/$name.o"; done
sdk=$(xcrun --sdk macosx --show-sdk-path)
for name in split whole alternate; do
	/usr/bin/ld -arch arm64 -platform_version macos 11.0 11.0 -syslibroot "$sdk" -e _start -dead_strip -map "$tmp/$name.map" -o "$tmp/$name" "$tmp/$name.o" -lSystem
done
/usr/bin/ld -arch arm64 -platform_version macos 11.0 11.0 -syslibroot "$sdk" -e _start -dead_strip -map "$tmp/reach.map" -o "$tmp/reach" "$tmp/reach.o" "$tmp/target.o" -lSystem
/usr/bin/ld -arch arm64 -platform_version macos 11.0 11.0 -syslibroot "$sdk" -e _start -dead_strip -map "$tmp/zero.map" -o "$tmp/zero" "$tmp/zero.o" -lSystem
/usr/bin/ld -arch arm64 -platform_version macos 11.0 11.0 -syslibroot "$sdk" -e _start -dead_strip -undefined dynamic_lookup -o "$tmp/weak-link" "$tmp/weak-live.o" "$tmp/strong-dead.o" -lSystem
xcrun dyld_info -fixups "$tmp/weak-link" > "$tmp/weak.fixups"
grep '_shared_missing' "$tmp/weak.fixups" > "$tmp/weak.row"
if grep -q '\[weak-import\]' "$tmp/weak.row"; then printf 'true\n' > "$tmp/weak.expected"; else printf 'false\n' > "$tmp/weak.expected"; fi
ruby - "$tmp/weak.fixups" > "$tmp/binds.expected" <<'RUBY'
File.foreach(ARGV[0]) do |line|
  match = line.match(/\A\s*__DATA\s+__data\s+(0x[0-9A-Fa-f]+)\s+bind\s+<flat-namespace>\/_shared_missing(?:\s+\+\s+(0x[0-9A-Fa-f]+))?(.*?)\s*\z/)
  next unless match
  addend = match[2] ? match[2].to_i(16) : 0
  addend -= 1 << 64 if addend >= 1 << 63
  puts "#{match[1].to_i(16) - 0x100004000} #{addend} #{match[3].include?('[weak-import]')}"
end
RUBY
grep -q '<<dead>>.*_dead' "$tmp/split.map"
if grep -q '<<dead>>.*_dead' "$tmp/whole.map"; then echo 'Apple ld stripped a non-subsections object' >&2; exit 1; fi
grep -q '0x00000008.*_live' "$tmp/alternate.map"
grep -q '0x00000000.*_alternate' "$tmp/alternate.map"
grep -q '<<dead>>.*_dead' "$tmp/alternate.map"
grep -q '<<dead>>.*_zero_dead0' "$tmp/zero.map"
grep -q '<<dead>>.*_zero_dead1' "$tmp/zero.map"
ruby - "$tmp/zero.map" > "$tmp/zero.expected" <<'RUBY'
base = nil
File.foreach(ARGV[0]) do |line|
  section = line.match(/\A(0x[0-9A-Fa-f]+)\s+0x[0-9A-Fa-f]+\s+__DATA\s+__bss\s*\z/)
  base = section[1].to_i(16) if section
  symbol = line.match(/\A(0x[0-9A-Fa-f]+)\s+0x[0-9A-Fa-f]+\s+\[\s*\d+\]\s+_zero_live\s*\z/)
  puts(symbol[1].to_i(16) - base) if symbol && base
end
RUBY
ruby - "$tmp/split.map" > "$tmp/expected" <<'RUBY'
File.foreach(ARGV[0]) do |line|
  match = line.match(/\A(?:0x[0-9A-Fa-f]+|<<dead>>)\s+(0x[0-9A-Fa-f]+)\s+\[\s*\d+\]\s+(_start|_live|_dead|_kept)\s*\z/)
  next unless match
  puts "#{match[2]} #{match[1].to_i(16)} #{match[2] == '_kept'}"
end
RUBY
ruby - "$tmp/reach.map" > "$tmp/reach.expected" <<'RUBY'
names = %w[_start _dead _kept _other _final _unused _retained _root_pointer local_data _dead_data]
File.foreach(ARGV[0]) do |line|
  match = line.match(/\A(0x[0-9A-Fa-f]+|<<dead>>)\s+0x[0-9A-Fa-f]+\s+\[\s*\d+\]\s+(\S+)\s*\z/)
  next unless match && names.include?(match[2])
  puts "#{match[2]} #{match[1] != '<<dead>>'}"
end
RUBY
ruby - "$tmp/reach.map" > "$tmp/layout.expected" <<'RUBY'
bases = {}
names = { '_start'=>'__text', '_kept'=>'__text', '_other'=>'__text', '_final'=>'__text',
          '_retained'=>'__text', '_root_pointer'=>'__data', 'local_data'=>'__data' }
File.foreach(ARGV[0]) do |line|
  section = line.match(/\A(0x[0-9A-Fa-f]+)\s+0x[0-9A-Fa-f]+\s+__(?:TEXT|DATA)\s+(__text|__data)\s*\z/)
  bases[section[2]] = section[1].to_i(16) if section
  symbol = line.match(/\A(0x[0-9A-Fa-f]+)\s+0x[0-9A-Fa-f]+\s+\[\s*\d+\]\s+(\S+)\s*\z/)
  next unless symbol && names.key?(symbol[2])
  section_name = names.fetch(symbol[2])
  puts "#{symbol[2]} #{section_name} #{symbol[1].to_i(16) - bases.fetch(section_name)}"
end
RUBY
ruby - "$tmp/reach.map" "$tmp/reach" > "$tmp/relocated.expected" <<'RUBY'
symbols = {}
File.foreach(ARGV[0]) do |line|
  match = line.match(/\A(0x[0-9A-Fa-f]+)\s+0x[0-9A-Fa-f]+\s+\[\s*\d+\]\s+(\S+)\s*\z/)
  symbols[match[2]] = match[1].to_i(16) if match
end
image = File.binread(ARGV[1])
%w[_start _kept _other _final _retained].each do |name|
  $stdout.write(image.byteslice(symbols.fetch(name) - 0x100000000, 4))
end
RUBY
export MEH_CACHE_DIR="$tmp/cache" MEH_MACHO_ATOM_DIR="$tmp"
mkdir "$tmp/unit"
cp "$root/tests/object/macho_atoms.meh" "$tmp/unit/main.meh"
cp -R "$root/tests/object/atomcheck" "$tmp/unit/"
for backend in '' llvm; do
	MEH_BACKEND="$backend" "$compiler" test "$tmp/unit/main.meh" --stdlib "$root/stdlib" --static-runtime --static-stdlib --workers 1 --timeout 60
	LC_ALL=C sort "$tmp/expected" > "$tmp/expected.sorted"
	LC_ALL=C sort "$tmp/actual" > "$tmp/actual.sorted"
	diff -u "$tmp/expected.sorted" "$tmp/actual.sorted"
	LC_ALL=C sort "$tmp/reach.expected" > "$tmp/reach.expected.sorted"
	LC_ALL=C sort "$tmp/reach.actual" > "$tmp/reach.actual.sorted"
	diff -u "$tmp/reach.expected.sorted" "$tmp/reach.actual.sorted"
	LC_ALL=C sort "$tmp/layout.expected" > "$tmp/layout.expected.sorted"
	LC_ALL=C sort "$tmp/layout.actual" > "$tmp/layout.actual.sorted"
	diff -u "$tmp/layout.expected.sorted" "$tmp/layout.actual.sorted"
	cmp "$tmp/relocated.expected" "$tmp/relocated.actual"
	cmp "$tmp/weak.expected" "$tmp/weak.actual"
	LC_ALL=C sort "$tmp/binds.expected" > "$tmp/binds.expected.sorted"
	LC_ALL=C sort "$tmp/binds.actual" > "$tmp/binds.actual.sorted"
	diff -u "$tmp/binds.expected.sorted" "$tmp/binds.actual.sorted"
	if ! xcrun dyld_info -validate_only "$tmp/retained.image" > "$tmp/retained.validation" 2>&1 || [ "$(wc -l < "$tmp/retained.validation")" -ne 1 ]; then cat "$tmp/retained.validation" >&2; exit 1; fi
	/usr/bin/codesign -s - -f "$tmp/retained.image"
	chmod +x "$tmp/retained.image"
	status=0; "$tmp/retained.image" || status=$?
	[ "$status" = 23 ] || { echo "retained-atom executable returned $status" >&2; exit 1; }
done
