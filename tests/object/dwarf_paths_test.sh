#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: dwarf_paths_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
work=$(mktemp -d /tmp/meh-dwarf-paths.XXXXXX)
mkdir -p "$root/.bench-work"
inside=$(mktemp -d "$root/.bench-work/dwarf-paths.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$work" "$inside"; else printf 'DWARF path artefacts: %s %s\n' "$work" "$inside" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
bound=$(command -v gtimeout || command -v timeout)
compare=${MEH_DWARF_COMPARE:-$root/tests/object/dwarf_info/compare_lines.rb}
export MEH_CACHE_DIR="$work/cache" GOCACHE="${GOCACHE:-$work/go-cache}"
. "$root/tests/object/source_groups.sh"
source=$(object_test_source "$root/tests/object/macho_dsym_reader.meh" "$work/unit")
go build -o "$work/reference" "$root/tests/object/dwarf_info/reference.go" "$root/tests/object/dwarf_info/lines.go" "$root/tests/object/dwarf_info/ranges.go"
cd "$root"
for location in "$inside" "$work/outside"; do
	for directory in plain 'source 雪 with spaces'; do
		place="$location/$directory"
		mkdir -p "$place/inner"
		printf 'static int value(void) { return 7; }\n' > "$place/header space.h"
		printf '#include "header space.h"\nint main(void) { return value(); }\n' > "$place/body.c"
		relative=$(ruby -rpathname -e 'puts Pathname.new(ARGV[0]).relative_path_from(Pathname.new(ARGV[1]))' "$place" "$root")
		for spelling in absolute relative dot local; do
			input="$place/body.c"
			case "$spelling" in relative) input="$relative/body.c" ;; dot) input="$relative/inner/.././body.c" ;; local) input=body.c ;; esac
			image="$place/$spelling"
			if [ "$spelling" = local ]; then
				(cd "$place" && /usr/bin/clang -gdwarf-5 -O0 -c "$input" -o "$image.o")
			else
				/usr/bin/clang -gdwarf-5 -O0 -c "$input" -o "$image.o"
			fi
			/usr/bin/clang "$image.o" -o "$image"
			/usr/bin/dsymutil "$image" -o "$image.dSYM"
			debug="$image.dSYM/Contents/Resources/DWARF/$spelling"
			"$work/reference" "$debug" lines > "$image.expected"
			/usr/bin/dwarfdump --debug-line "$debug" > "$image.llvm"
		done
	done
done
for backend in '' llvm; do
	MEH_BACKEND="$backend" "$bound" -k 5 300 "$compiler" build "$source" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib --force -o "$work/check" > "$work/build.log" 2>&1 || { cat "$work/build.log" >&2; exit 1; }
	for location in "$inside" "$work/outside"; do
		for directory in plain 'source 雪 with spaces'; do
			for spelling in absolute relative dot local; do
				image="$location/$directory/$spelling"
				MEH_LEAK=1 "$bound" -k 2 15 "$work/check" --lines "$image.dSYM/Contents/Resources/DWARF/$spelling" > "$work/actual" 2> "$work/leaks"
				grep -q '^meh leak report: 0 object(s) never freed' "$work/leaks"
				ruby "$compare" "$image.expected" "$work/actual" "$image.llvm" api
				if [ "$spelling" = dot ]; then
					ruby -e 'abort "decoder discarded encoded dot components" unless File.readlines(ARGV[0]).any? { |line| line.start_with?("F ") && [line.split.last].pack("H*").include?("/inner/.././body.c") }' "$work/actual"
				fi
				# Keep the independent path assertion effective: a wrong path
				# must fail even when all addresses and line rows are unchanged.
				ruby -e 'lines = File.readlines(ARGV[0]); row = lines.index { |s| s.start_with?("F ") }; fields = lines.fetch(row).split; fields[-1] = "/wrong/path".unpack1("H*"); lines[row] = fields.join(" ") + "\n"; File.write(ARGV[1], lines.join)' "$work/actual" "$work/wrong"
				if ruby "$compare" "$image.expected" "$work/wrong" "$image.llvm" api > "$work/rejected" 2>&1; then echo 'accepted wrong independent source path' >&2; exit 1; fi
			done
		done
	done
	done
echo 'DWARF paths: native/LLVM, inside/outside, relative/absolute, spaces, Unicode and dot components passed'
