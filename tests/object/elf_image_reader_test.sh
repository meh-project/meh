#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: elf_image_reader_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
tmp=$(mktemp -d /tmp/meh-elf-image-reader.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'ELF image reader artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
. "$root/tests/object/source_groups.sh"
source_elf_image_reader=$(object_test_source "$root/tests/object/elf_image_reader.meh" "$tmp/source-elf_image_reader")
dump=$(sh "$root/scripts/llvm-tool.sh" llvm-readobj)
linker=$(sh "$root/scripts/llvm-tool.sh" ld.lld)
stripper=$(sh "$root/scripts/llvm-tool.sh" llvm-strip)
cc=$(sh "$root/scripts/llvm-tool.sh" clang)
ruby "$root/tests/object/elf_image_reader/fixtures.rb" "$tmp"
ruby "$root/tests/object/elf_image_reader/symbols.rb" "$tmp"
ruby "$root/tests/object/elf_image_reader/relocations.rb" "$tmp"
ruby "$root/tests/object/elf_image_reader/dynamic.rb" "$tmp"
ruby "$root/tests/object/elf_image_reader/relr.rb" "$tmp"
printf 'extern int imported(void); int value; int exported(void) { return imported()+value; }\n' > "$tmp/body.c"
printf 'int imported(void) { return 7; }\n' > "$tmp/provider.c"
printf 'extern int imported(void); __attribute__((visibility("hidden"))) int call(void) { return imported(); }\n' > "$tmp/undefined.c"
printf '__attribute__((visibility("hidden"))) int hidden(void) { return 3; }\n' > "$tmp/empty.c"
ruby -e 'puts "static int local; void *pointers[] = {#{(["&local"] * 72).join(",")}};"' > "$tmp/relative.c"
for target in x86_64-linux-gnu aarch64-linux-gnu i386-linux-gnu powerpc-linux-gnu powerpc64-linux-gnu mips64-linux-gnuabi64 mips64el-linux-gnuabi64; do
	"$cc" --target="$target" -fPIC -c "$tmp/body.c" -o "$tmp/$target.o"
	"$cc" --target="$target" -fPIC -c "$tmp/provider.c" -o "$tmp/$target-provider.o"
	"$linker" -shared -soname libfixture.so "$tmp/$target.o" -o "$tmp/$target.so"
	"$linker" -e exported "$tmp/$target.o" "$tmp/$target-provider.o" -o "$tmp/$target.exe"
	"$linker" -shared -soname libprovider.so "$tmp/$target-provider.o" -o "$tmp/$target-provider.so"
	"$linker" -pie --dynamic-linker /lib/ld-meh-fixture.so -e exported "$tmp/$target.o" "$tmp/$target-provider.so" -o "$tmp/$target.pie"
	"$stripper" --strip-all "$tmp/$target.so" -o "$tmp/$target-stripped.so"
	"$stripper" --strip-all "$tmp/$target.pie" -o "$tmp/$target-stripped.pie"
	case "$target" in x86_64-*|aarch64-*|i386-*)
		"$cc" --target="$target" -fPIC -c "$tmp/relative.c" -o "$tmp/$target-relative.o"
		"$linker" -shared --pack-dyn-relocs=relr "$tmp/$target-relative.o" -o "$tmp/$target-relative.so"
		"$linker" -shared "$tmp/$target-relative.o" -o "$tmp/$target-relative-plain.so" ;;
	esac
	case "$target" in x86_64-*|aarch64-*|i386-*)
		for style in sysv gnu; do "$linker" -shared --hash-style="$style" "$tmp/$target.o" -o "$tmp/$target-$style.so"; done ;;
	esac
done
for variant in undefined empty; do
	"$cc" --target=x86_64-linux-gnu -fPIC -c "$tmp/$variant.c" -o "$tmp/$variant.o"
	"$linker" -shared --hash-style=gnu "$tmp/$variant.o" -o "$tmp/$variant.so"
done
ruby "$root/tests/object/elf_image_reader/sectionless.rb" "$tmp" "$dump"
ruby "$root/tests/object/elf_image_reader/dynamic_relocations.rb" "$tmp"
for image in "$tmp"/wire-*.elf "$tmp"/*.o "$tmp"/*.so "$tmp"/*.exe "$tmp"/*.pie; do
	"$dump" --elf-output-style=JSON --file-header --sections --program-headers --symbols --dyn-symbols --relocations --expand-relocs --dynamic-table "$image" > "$image.json"
	ruby "$root/tests/object/elf_image_reader/reference.rb" "$image.json" "$image" > "$image.expected"
done
export MEH_CACHE_DIR="$tmp/cache"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected-leaks"
for backend in '' llvm; do
	MEH_BACKEND="$backend" "$compiler" build "$source_elf_image_reader" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib -o "$tmp/check"
	for image in "$tmp"/wire-*.elf "$tmp"/*.o "$tmp"/*.so "$tmp"/*.exe "$tmp"/*.pie; do
		MEH_LEAK=1 "$tmp/check" "$image" > "$tmp/actual" 2> "$tmp/leaks"
		diff -u "$image.expected" "$tmp/actual"; cmp "$tmp/expected-leaks" "$tmp/leaks"
	done
	MEH_LEAK=1 "$tmp/check" "$tmp"/bad-*.elf 2> "$tmp/leaks"
	cmp "$tmp/expected-leaks" "$tmp/leaks"
	MEH_BACKEND="$backend" "$compiler" build "$root/tools/mob/main.meh" --stdlib "$root/stdlib" --static-runtime --static-stdlib -o "$tmp/mob"
	for image in "$tmp"/wire-*.elf "$tmp"/*.o "$tmp"/*.so "$tmp"/*.exe "$tmp"/*.pie; do
		"$tmp/mob" "$image" > "$tmp/inspection"
		ruby "$root/tests/object/elf_image_reader/check_mob.rb" "$image" "$image.expected" "$tmp/inspection"
	done
	for image in "$tmp"/bad-*.elf; do
		if "$tmp/mob" "$image" > "$tmp/rejected" 2> "$tmp/error"; then echo "mob accepted $image" >&2; exit 1; fi
		test ! -s "$tmp/rejected"; grep -q '^mob:' "$tmp/error"
	done
done
printf 'ELF image reader: native container fields, byte orders, widths and malformed tables pass\n'
