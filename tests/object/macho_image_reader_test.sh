#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: macho_image_reader_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
tmp=$(mktemp -d /tmp/meh-macho-image-reader.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Mach-O image reader artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
. "$root/tests/object/source_groups.sh"
source_macho_image_reader=$(object_test_source "$root/tests/object/macho_image_reader.meh" "$tmp/source-macho_image_reader")
/usr/bin/clang -Wall -Wextra -Werror "$root/tests/object/macho_image_reader/probe.c" -o "$tmp/probe"
"$tmp/probe" fixtures "$tmp"
cat > "$tmp/body.s" <<'ASM'
.text
.p2align 2
.globl _start, _answer, _weak_answer, _absolute_value, _lazy_call
.weak_definition _weak_answer
_absolute_value = 19
.private_extern _private
_start:
 bl _dwarf_frame
 bl _answer
 mov x16, #1
 svc #0x80
_answer:
local_answer:
.cfi_startproc
 mov w0, #37
 ret
.cfi_endproc
_private: ret
_weak_answer: ret
_lazy_call: b _getpid
.globl _dwarf_frame
_dwarf_frame:
.cfi_startproc
 stp x29, x30, [sp, #-16]!
.cfi_def_cfa_offset 16
.cfi_offset w29, -16
.cfi_offset w30, -8
 mov x29, sp
.cfi_def_cfa w29, 16
 ldp x29, x30, [sp], #16
 ret
.cfi_endproc
.data
.p2align 3
.globl _pointer
_pointer: .quad _getpid
.quad _getpid+4, _getpid-4, _answer, _weak_answer, _imported_weak
.zerofill __DATA,__bss,_zero,24,3
.subsections_via_symbols
ASM
/usr/bin/clang -target arm64-apple-macos15 -c "$tmp/body.s" -o "$tmp/body.o"
cat > "$tmp/provider.s" <<'ASM'
.text
.globl _answer, _imported_weak
.weak_definition _answer, _imported_weak
_answer: ret
_imported_weak: ret
.subsections_via_symbols
ASM
/usr/bin/clang -target arm64-apple-macos15 -c "$tmp/provider.s" -o "$tmp/provider.o"
sdk=$(/usr/bin/xcrun --sdk macosx --show-sdk-path)
/usr/bin/ld -arch arm64 -platform_version macos 15 15 -syslibroot "$sdk" -lSystem -dylib -install_name "$tmp/provider.dylib" "$tmp/provider.o" -o "$tmp/provider.dylib"
export MEH_CACHE_DIR="$tmp/cache"
objdump=$(sh "$root/scripts/llvm-tool.sh" llvm-objdump)
framedump=$(sh "$root/scripts/llvm-tool.sh" llvm-dwarfdump)
MEH_BACKEND= "$compiler" build "$root/tools/mld/main.meh" --stdlib "$root/stdlib" --static-runtime --static-stdlib -o "$tmp/mld"
for kind in executable dylib; do
	set -- -e _start; [ "$kind" != dylib ] || set -- -dylib -install_name @rpath/reader.dylib
	"$tmp/mld" -arch arm64 -platform_version macos 15 15 -syslibroot "$sdk" -rpath '@loader_path/library space' "$@" -o "$tmp/meh-$kind" "$tmp/body.o" -lSystem "$tmp/provider.dylib"
	/usr/bin/ld -arch arm64 -platform_version macos 15 15 -syslibroot "$sdk" -rpath '@loader_path/library space' -no_fixup_chains "$@" -o "$tmp/apple-$kind" "$tmp/body.o" -lSystem "$tmp/provider.dylib"
	/usr/bin/codesign -s - -f "$tmp/meh-$kind"
done
ruby "$root/tests/object/macho_image_reader/frame_errors.rb" "$tmp/meh-executable" "$tmp"
ruby "$root/tests/object/macho_image_reader/signature_errors.rb" "$tmp/meh-executable" "$tmp"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected-leaks"
for backend in '' llvm; do
	MEH_BACKEND="$backend" "$compiler" build "$source_macho_image_reader" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib -o "$tmp/check"
	for image in "$tmp/fixture.dylib" "$tmp/meh-executable" "$tmp/meh-dylib" "$tmp/apple-executable" "$tmp/apple-dylib"; do
		"$tmp/probe" inspect "$image" > "$tmp/expected"
		MEH_LEAK=1 "$tmp/check" "$image" > "$tmp/actual" 2> "$tmp/leaks"
		cmp "$tmp/expected" "$tmp/actual"
		cmp "$tmp/expected-leaks" "$tmp/leaks"
	done
	MEH_LEAK=1 "$tmp/check" "$tmp"/bad-* 2> "$tmp/leaks"
	cmp "$tmp/expected-leaks" "$tmp/leaks"
	MEH_BACKEND="$backend" "$compiler" build "$root/tools/mob/main.meh" --stdlib "$root/stdlib" --static-runtime --static-stdlib -o "$tmp/mob"
	"$tmp/mob" "$tmp/fixture.dylib" > "$tmp/inspection"
	grep -q 'encoded-payload=f0debc9a78563412' "$tmp/inspection"
	grep -q 'symbol 2: _max type=3 section=0 descriptor=0 value=18446744073709551615' "$tmp/inspection"
	grep -q 'target=_private' "$tmp/inspection"
	for image in "$tmp/meh-executable" "$tmp/meh-dylib" "$tmp/apple-executable" "$tmp/apple-dylib"; do
		"$tmp/mob" "$image" > "$tmp/inspection"
		grep -q 'LC_SYMTAB' "$tmp/inspection"; grep -q 'LC_CODE_SIGNATURE' "$tmp/inspection"
		grep -q '__DATA,__bss.*memory=24.*zero-fill=true' "$tmp/inspection"
		grep -q 'name=@loader_path/library space' "$tmp/inspection"
		grep -q '^compact-unwind: version=1 ' "$tmp/inspection"
		grep -q '^unwind-range: .*encoding=33554432 ' "$tmp/inspection"
		for variant in "$image" "$image.stripped"; do
			if [ "$variant" != "$image" ]; then
				cp "$image" "$variant"
				case "$image" in *-dylib) /usr/bin/strip -x "$variant" ;; *) /usr/bin/strip "$variant" ;; esac
				/usr/bin/codesign -s - -f "$variant"
			fi
			"$tmp/mob" "$variant" > "$tmp/inspection"
			"$framedump" --eh-frame "$variant" > "$tmp/platform-frames"
			ruby "$root/tests/object/macho_image_reader/check_frames.rb" "$variant" "$tmp/platform-frames" "$tmp/inspection"
			/usr/bin/codesign -d --verbose=4 "$variant" > "$tmp/platform-signature" 2>&1
			ruby "$root/tests/object/macho_image_reader/check_signatures.rb" "$variant" "$tmp/platform-signature" "$tmp/inspection"
			mode=all
			case "$image" in
				*/apple-*) mode=apple-current; "$objdump" --macho --rebase --weak-bind --lazy-bind "$variant" > "$tmp/platform-fixups" ;;
				*) "$objdump" --macho --rebase --bind --weak-bind --lazy-bind "$variant" > "$tmp/platform-fixups" ;;
			esac
			ruby "$root/tests/object/macho_image_reader/check_fixups.rb" "$variant" "$tmp/platform-fixups" "$tmp/inspection" "$mode"
			/usr/bin/dyld_info -exports "$variant" > "$tmp/platform-exports"
			ruby - "$tmp/platform-exports" "$tmp/inspection" <<'RUBY'
platform, inspection = ARGV
expected = File.readlines(platform).map do |line|
  match = line.match(/^\s+0x([0-9a-f]+)\s+(\S+)(.*)$/i)
  next unless match
  flags = match[3].scan(/\[([^\]]+)\]/).sum do |name|
    { 'absolute' => 2, 'weak-def' => 4 }.fetch(name[0])
  end
  [match[2], flags, match[1].to_i(16)]
end.compact.sort
actual = File.readlines(inspection).map do |line|
  match = line.match(/^export: (\S+) flags=(\d+) value=(\d+) resolver=(\d+) reexport-ordinal=(\d+) reexport-name=(.*)$/)
  next unless match
  raise 'unexpected fixture resolver/re-export' unless match[4] == '0' && match[5] == '0' && match[6].empty?
  [match[1], match[2].to_i, match[3].to_i]
end.compact.sort
raise "export mismatch: #{expected.inspect} vs #{actual.inspect}" if expected.empty? || actual != expected
RUBY
		done
	done
	for image in "$tmp"/bad-*; do
		if "$tmp/mob" "$image" > "$tmp/rejected" 2>&1; then echo "mob accepted $image" >&2; exit 1; fi
	done
	for image in "$tmp"/frame-bad-*; do
		if "$tmp/mob" "$image" > "$tmp/rejected" 2> "$tmp/error"; then echo "mob accepted $image" >&2; exit 1; fi
		test ! -s "$tmp/rejected"
		grep -Eq 'eh_frame: invalid record length|compact unwind hint does not reference an FDE boundary|DWARF frame function range overflows' "$tmp/error"
	done
	for image in "$tmp"/signature-bad-*; do
		if "$tmp/mob" "$image" > "$tmp/rejected" 2> "$tmp/error"; then echo "mob accepted $image" >&2; exit 1; fi
		test ! -s "$tmp/rejected"
		grep -Eq 'code-signature|CodeDirectory' "$tmp/error"
	done
done
printf 'Mach-O image reader and mob: Apple/native containers, symbols, STABS, unknown commands and malformed extents pass\n'
