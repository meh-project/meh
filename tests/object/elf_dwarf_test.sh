#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: elf_dwarf_test.sh COMPILER}
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-elf-dwarf-check.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$work"; else echo "ELF DWARF artefacts: $work" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run_checked()
{
	output_file=$1
	errors_file=$2
	shift 2
	if ! "$@" > "$output_file" 2> "$errors_file"; then
		echo "failed command: $*" >&2
		cat "$output_file" "$errors_file" >&2
		exit 1
	fi
}
cc=$(sh "$root/scripts/llvm-tool.sh" clang)
ld=$(sh "$root/scripts/llvm-tool.sh" ld.lld)
objcopy=$(sh "$root/scripts/llvm-tool.sh" llvm-objcopy)
dump=$(sh "$root/scripts/llvm-tool.sh" llvm-dwarfdump)
export GOCACHE="${GOCACHE:-$work/go-cache}" MEH_CACHE_DIR="${MEH_CACHE_DIR:-$work/cache}"
go build -o "$work/reference" "$root/tests/object/dwarf_info/reference.go" "$root/tests/object/dwarf_info/lines.go" "$root/tests/object/dwarf_info/ranges.go"
ruby "$root/tests/object/elf_dwarf/fixtures.rb" "$work"
cat > "$work/body.c" <<'C'
static int global = 7;
int entry(int value) { int result = value + global; return result * 3; }
int another(int value) { return entry(value) + 1; }
int main(void) { return another(1); }
C
for target in x86_64-linux-gnu aarch64-linux-gnu i386-linux-gnu powerpc-linux-gnu powerpc64-linux-gnu mips64-linux-gnuabi64 mips64el-linux-gnuabi64; do
	"$cc" --target="$target" -g -gdwarf-4 -O1 -ffunction-sections -fdata-sections -c "$work/body.c" -o "$work/$target.o"
	"$ld" -e entry "$work/$target.o" -o "$work/$target.elf"
	"$ld" -shared "$work/$target.o" -o "$work/$target.so"
done
"$cc" --target=x86_64-linux-gnu -g -gdwarf-5 -O1 -ffunction-sections -fdata-sections -c "$work/body.c" -o "$work/v5.o"
"$ld" -e entry "$work/v5.o" -o "$work/v5.elf"
# GNU compression is emitted independently by fixtures.rb in both widths and
# byte orders; current LLVM objcopy emits the standard ELF compression header.
for ext in o elf; do "$objcopy" --compress-debug-sections=zlib "$work/v5.$ext" "$work/zlib.$ext"; done
for image in "$work"/wire-*.elf "$work"/*.o "$work"/*.so "$work"/v5.elf "$work"/x*.elf "$work"/aarch*.elf "$work"/i386*.elf "$work"/power*.elf "$work"/mips*.elf "$work"/zlib*.elf; do
	"$work/reference" "$image" > "$image.expected"
	"$work/reference" "$image" lines > "$image.lines"
	"$dump" --debug-line "$image" > "$image.llvm-lines"
done
case $(uname -s):$(uname -m) in Darwin:arm64)
	mkdir "$work/macho"
	/usr/bin/clang -g -gdwarf-5 -O1 -c "$work/body.c" -o "$work/macho/control.o"
	/usr/bin/clang "$work/macho/control.o" -o "$work/macho/control"
	/usr/bin/dsymutil "$work/macho/control" -o "$work/control.dSYM"
	control="$work/control.dSYM/Contents/Resources/DWARF/control"
	"$work/reference" "$control" > "$work/macho.expected"
	;;
esac
for backend in native llvm; do
	selection=
	[ "$backend" != llvm ] || selection=llvm
	MEH_BACKEND="$selection" "$compiler" build "$root/tools/mob/main.meh" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib -o "$work/mob-$backend" > "$work/build-$backend.log" 2>&1 || { cat "$work/build-$backend.log"; exit 1; }
	MEH_BACKEND="$selection" "$compiler" build "$root/tests/object/elf_dwarf/check.meh" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib -o "$work/check-$backend" > "$work/check-$backend.log" 2>&1 || { cat "$work/check-$backend.log"; exit 1; }
	run_checked "$work/inspection" "$work/leaks" env MEH_LEAK=1 "$work/mob-$backend" "$work/bad-zlib-type.elf"
	grep -q '^meh leak report: 0 object(s) never freed' "$work/leaks"
	if grep -q '^dwarf-' "$work/inspection"; then echo 'ordinary ELF inspection unexpectedly decoded DWARF' >&2; exit 1; fi
	for image in "$work"/wire-*.elf "$work"/*.o "$work"/*.so "$work"/v5.elf "$work"/x*.elf "$work"/aarch*.elf "$work"/i386*.elf "$work"/power*.elf "$work"/mips*.elf "$work"/zlib*.elf; do
		run_checked "$work/inspection" "$work/leaks" env MEH_LEAK=1 "$work/mob-$backend" --dwarf "$image"
		grep -q '^meh leak report: 0 object(s) never freed' "$work/leaks"
		ruby "$root/tests/object/dwarf_info/compare.rb" "$image.expected" "$work/inspection" || { echo "DIE comparison failed: $image" >&2; exit 1; }
		case $image in */wire-*) ;; *) ruby "$root/tests/object/dwarf_info/compare_lines.rb" "$image.lines" "$work/inspection" "$image.llvm-lines" || { echo "line comparison failed: $image" >&2; exit 1; } ;; esac
		run_checked "$work/check.out" "$work/leaks" env MEH_LEAK=1 "$work/check-$backend" "$image"
		grep -q '^meh leak report: 0 object(s) never freed' "$work/leaks"
	done
	if [ -n "${control:-}" ]; then
		run_checked "$work/inspection" "$work/leaks" env MEH_LEAK=1 "$work/mob-$backend" "$control"
		grep -q '^meh leak report: 0 object(s) never freed' "$work/leaks"
		ruby "$root/tests/object/dwarf_info/compare.rb" "$work/macho.expected" "$work/inspection"
	fi
	for image in "$work"/bad-*.elf; do
		if "$work/mob-$backend" --dwarf "$image" > "$work/rejected" 2> "$work/error"; then echo "accepted $image" >&2; exit 1; fi
		test ! -s "$work/rejected"
		grep -q '^mob:' "$work/error"
	done
	for image in "$work"/manual-*.elf; do
		run_checked "$work/inspection" "$work/leaks" env MEH_LEAK=1 "$work/mob-$backend" --dwarf "$image"
		grep -q '^meh leak report: 0 object(s) never freed' "$work/leaks"
		"$dump" --debug-info "$image" > "$work/llvm-info"
		ruby - "$image" "$work/inspection" "$work/llvm-info" <<'RUBY'
image, inspection, llvm = ARGV
expected = Integer(File.read(image.sub(/\.elf$/, '.value')))
line = File.readlines(inspection).find { |row| row.start_with?('dwarf-attribute: ') && row.match?(/\bname=28\b/) }
actual = line && line[/\bvalue=(\d+)/,1].to_i
reference = File.read(llvm)[/DW_AT_const_value\s+\(([^)]+)\)/,1]
abort "relocation boundary mismatch for #{image}" unless actual == expected && reference && Integer(reference) == expected
RUBY
		run_checked "$work/check.out" "$work/leaks" env MEH_LEAK=1 "$work/check-$backend" "$image"
		grep -q '^meh leak report: 0 object(s) never freed' "$work/leaks"
	done
	echo "ELF DWARF: $backend bounds, compression, relocations and independent records passed"
done
