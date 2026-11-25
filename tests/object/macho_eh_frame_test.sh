#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: macho_eh_frame_test.sh COMPILER}
mld=${2:-}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-macho-eh-frame.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Mach-O EH frame artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
. "$root/tests/object/source_groups.sh"
source_macho_eh_frame=$(object_test_source "$root/tests/object/macho_eh_frame.meh" "$tmp/source-macho_eh_frame")
dump=$(sh "$root/scripts/llvm-tool.sh" llvm-dwarfdump)
objdump=$(sh "$root/scripts/llvm-tool.sh" llvm-objdump)
cat > "$tmp/apple.s" <<'EOF'
.text
.globl _first, _second
_first:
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
_second:
.cfi_startproc
 sub sp, sp, #32
.cfi_def_cfa_offset 32
 stp x29, x30, [sp, #16]
.cfi_offset w29, -16
.cfi_offset w30, -8
 add x29, sp, #16
.cfi_def_cfa w29, 16
 ldp x29, x30, [sp, #16]
 add sp, sp, #32
 ret
.cfi_endproc
.subsections_via_symbols
EOF
/usr/bin/clang --target=arm64-apple-macos15 -c "$tmp/apple.s" -o "$tmp/apple.o"
cat > "$tmp/native.meh" <<'EOF'
fn add(value:int64) int64 { ret value + 1 }
fn main() { _ = add(6) }
EOF
MEH_BACKEND_OBJECT_ONLY=1 MEH_BACKEND= MEH_CACHE_DIR="$tmp/cache" "$compiler" build "$tmp/native.meh" --stdlib "$root/stdlib" --runtime none --static-runtime --static-stdlib --debug-info -o "$tmp/native.o"
cat > "$tmp/exception.cc" <<'CPP'
extern void may_throw();
extern void caught();
void invoke() {
  try { may_throw(); }
  catch (...) { caught(); }
}
CPP
cat > "$tmp/throw.cc" <<'CPP'
static bool did_catch;
void may_throw() { throw 42; }
void caught() { did_catch = true; }
void invoke();
int main() { invoke(); return did_catch ? 0 : 1; }
CPP
for arch in arm64 x86_64; do
 /usr/bin/clang++ -target "$arch-apple-macos15" -fsanitize=thread -c "$tmp/exception.cc" -o "$tmp/exception-$arch.o"
 /usr/bin/clang++ -target "$arch-apple-macos15" -c "$tmp/throw.cc" -o "$tmp/throw-$arch.o"
done
for object in apple native exception-arm64 exception-x86_64; do
 "$dump" --eh-frame "$tmp/$object.o" > "$tmp/$object.dump"
 ruby - "$tmp/$object.dump" > "$tmp/$object.expected" <<'RUBY'
record = nil
flush = lambda do
 next unless record
 if record[:kind] == 'CIE'
  puts "CIE #{record[:offset]} #{record[:size]} #{record[:version]} #{record[:code]} #{record[:data]} #{record[:return]}"
 else
  puts "FDE #{record[:offset]} #{record[:size]} #{record[:cie]} #{record[:range]}"
 end
end
File.foreach(ARGV[0]) do |line|
 if (m = line.match(/^([0-9a-f]+)\s+([0-9a-f]+)\s+[0-9a-f]+\s+(CIE|FDE)(.*)$/))
  flush.call
  record = { offset: m[1].to_i(16), size: m[2].to_i(16) + 4, kind: m[3] }
  if m[3] == 'FDE'
   r = m[4].match(/cie=([0-9a-f]+) pc=([0-9a-f]+)\.\.\.([0-9a-f]+)/) or abort 'missing FDE fields'
   record[:cie] = r[1].to_i(16); record[:range] = r[3].to_i(16) - r[2].to_i(16)
  end
 elsif record && record[:kind] == 'CIE'
  { version: /Version:\s+(\d+)/, code: /Code alignment factor:\s+(\d+)/,
    data: /Data alignment factor:\s+(-?\d+)/, return: /Return address column:\s+(\d+)/ }.each do |key, pattern|
   record[key] = Regexp.last_match(1).to_i if pattern.match(line)
  end
 end
end
flush.call
RUBY
done
for backend in '' llvm; do
 MEH_BACKEND="$backend" MEH_CACHE_DIR="$tmp/cache" "$compiler" build "$source_macho_eh_frame" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib --strip always -o "$tmp/test"
 MEH_MACHO_EH_DIR="$tmp" "$tmp/test"
 for object in apple native exception-arm64 exception-x86_64; do diff -u "$tmp/$object.expected" "$tmp/$object.actual"; done
done
if [ -z "$mld" ]; then
 mld="$tmp/mld"
 MEH_CACHE_DIR="$tmp/cache" "$compiler" build "$root/tools/mld" --stdlib "$root/stdlib" --static-runtime --static-stdlib -o "$mld"
fi
sdk=$(xcrun --sdk macosx --show-sdk-path)
runtime=$(xcrun clang -print-resource-dir)/lib/darwin/libclang_rt.tsan_osx_dynamic.dylib
for arch in arm64 x86_64; do
 for mode in full live; do
  for linker in apple meh; do
   image="$tmp/exception-$arch-$mode-$linker"
   tool=$mld; set --
   if [ "$linker" = apple ]; then tool=/usr/bin/ld; set -- -no_fixup_chains; fi
   if [ "$mode" = live ]; then set -- "$@" -dead_strip; fi
   "$tool" -arch "$arch" -platform_version macos 15 15 -syslibroot "$sdk" -lSystem -lc++ -rpath "$(dirname "$runtime")" "$@" "$runtime" -o "$image" "$tmp/exception-$arch.o" "$tmp/throw-$arch.o"
   xcrun dyld_info -validate_only "$image"
   "$dump" --eh-frame "$image" > "$image.frames"
   if [ "$linker:$arch" = apple:x86_64 ]; then
    "$objdump" --macho --unwind-info "$image" > "$image.unwind"
    grep -q 'personality\[1\]:' "$image.unwind"
    grep -q 'function offset=.*LSDA offset=' "$image.unwind"
   else
    grep -q 'Augmentation:.*"zPLR"' "$image.frames"
    grep -q 'Personality Address:' "$image.frames"
    grep -q 'LSDA Address:' "$image.frames"
   fi
   if /usr/bin/arch "-$arch" /usr/bin/true 2>/dev/null; then
    TSAN_OPTIONS=halt_on_error=1 "$image"
   else
    printf '%s: runtime unavailable for %s\n' "$linker" "$arch"
   fi
  done
 done
done
