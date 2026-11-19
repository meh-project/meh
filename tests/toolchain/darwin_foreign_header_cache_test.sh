#!/bin/sh
set -eu
compiler=${1:?usage: darwin_foreign_header_cache_test.sh COMPILER FROZEN_STDLIB [CACHE_DIR] [RECEIPT_DIR]}
stdlib=${2:?frozen stdlib required}
cache=${3:-}
receipts=${4:-}
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-foreign-header.XXXXXX")
cleanup()
{
	status=$?
	if [ -n "$receipts" ]; then
		mkdir -p "$receipts"
		for file in "$tmp"/*.log; do [ ! -f "$file" ] || cp "$file" "$receipts/"; done
	fi
	if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Foreign header cache artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
find "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" >> "$tmp/frozen.sha256"
fail() { printf 'darwin_foreign_header_cache_test: %s\n' "$*" >&2; exit 1; }
limit=$(command -v gtimeout || command -v timeout || true)
[ -n "$limit" ] || fail 'timeout command required'
[ -n "$cache" ] || cache="$tmp/cache"
export MEH_CACHE_DIR="$cache"
export MEH_BACKEND=
unset MEH_LEAK MEH_PROFILE_OUTPUT MEH_MEMORY_STATS MEH_CORO_STATS
mkdir "$tmp/foreign" "$tmp/pure" "$tmp/library" "$tmp/pure-library"
printf 'fn main() int64 { ret 0 }\n' > "$tmp/pure/main.meh"
printf '@mod pure_library\nfn Value() int64 { ret 0 }\n' > "$tmp/pure-library/main.meh"
prepare_language()
{
 kind=$1
 case "$kind" in
  c) extension=c; linkage= ;;
  cpp) extension=cpp; linkage='extern "C" ' ;;
  objc) extension=m; linkage= ;;
  objcpp) extension=mm; linkage='extern "C" ' ;;
  *) fail "unsupported foreign language: $kind" ;;
 esac
 printf '@impl %s nativeValue "native.%s"\nextern fn nativeValue() int64\nfn main() int64 { ret nativeValue() }\n' "$kind" "$extension" > "$tmp/foreign/main.meh"
 printf '@mod foreign_library\n@impl %s nativeValue "native.%s"\nextern fn nativeValue() int64\nfn Value() int64 { ret nativeValue() }\n' "$kind" "$extension" > "$tmp/library/main.meh"
 printf '#include "value.h"\n%slong long nativeValue(void) { return NATIVE_VALUE; }\n' "$linkage" > "$tmp/foreign/native.$extension"
 cp "$tmp/foreign/native.$extension" "$tmp/library/native.$extension"
 shasum -a 256 "$tmp/foreign/main.meh" "$tmp/foreign/native.$extension" "$tmp/library/main.meh" "$tmp/library/native.$extension" > "$tmp/language.sha256"
}
build()
{
	label=$1; source=$2; output=$3; expected=$4; cached=$5
	if ! MEH_BACKEND="$selection" "$limit" -k 5 90 "$compiler" build "$source" --stdlib "$stdlib" --runtime none --static-runtime --static-stdlib --linker "$selected" --profile release --strip never --verbose -o "$output" > "$tmp/$label.log" 2>&1; then
		cat "$tmp/$label.log" >&2; fail "$label build failed"
	fi
	status=0
	"$limit" -k 2 10 "$output" > "$tmp/$label.run.log" 2>&1 || status=$?
	[ "$status" = "$expected" ] || fail "$label returned $status, expected $expected"
	if grep -Fq "BUILD $output: up to date (cached)" "$tmp/$label.log"; then actual=yes; else actual=no; fi
	[ "$actual" = "$cached" ] || fail "$label artifact cache reuse was $actual, expected $cached"
}
build_library()
{
	label=$1; source=$2; output=$3; expected=$4; cached=$5
	set -- "$compiler"
	if [ "$source" = "$tmp/pure-library" ]; then set -- env CC=/missing/unused CXX=/missing/unused "$@"; fi
	if ! MEH_BACKEND="$selection" "$limit" -k 5 90 "$@" build "$source" --stdlib "$stdlib" --runtime none --static-runtime --static-stdlib --linker "$selected" --profile release --strip never --verbose -o "$output" > "$tmp/$label.log" 2>&1; then
		cat "$tmp/$label.log" >&2; fail "$label build failed"
	fi
	if grep -Fq "BUILD $output: up to date (cached)" "$tmp/$label.log"; then actual=yes; else actual=no; fi
	[ "$actual" = "$cached" ] || fail "$label artifact cache reuse was $actual, expected $cached"
	if [ "$expected" != none ]; then
		/usr/bin/otool -tvV "$output" > "$tmp/$label.disassembly.log"
		hex=0x11; [ "$expected" = 17 ] || hex=0x1d
		awk '/^_nativeValue:$/ { selected=1; next } selected && /^[[:xdigit:]]+[[:space:]]/ { print; next } selected { exit }' "$tmp/$label.disassembly.log" > "$tmp/$label.native.log"
		grep -Eq "#($hex|$expected)([[:space:]]|$)" "$tmp/$label.native.log" || fail "$label omitted the expected independent foreign return constant"
	fi
}
backends=${MEH_FOREIGN_HEADER_BACKENDS:-native llvm}
languages=${MEH_FOREIGN_HEADER_LANGUAGES:-c cpp objc objcpp}
for backend in $backends; do
 case "$backend" in
  native) selection=; defaults='mld /usr/bin/ld' ;;
  llvm) selection=llvm; defaults='mld /usr/bin/ld' ;;
  *) fail "unsupported backend: $backend" ;;
 esac
 linker_index=0
 for selected in ${MEH_FOREIGN_HEADER_LINKERS:-$defaults}; do
  linker_index=$((linker_index + 1))
  mode="$backend-linker$linker_index"
  build "$mode-pure-cold" "$tmp/pure" "$tmp/pure-$mode" 0 no
  build "$mode-pure-warm" "$tmp/pure" "$tmp/pure-$mode" 0 yes
  build_library "$mode-static-pure-cold" "$tmp/pure-library" "$tmp/libpure-$mode.lib" none no
  build_library "$mode-static-pure-warm" "$tmp/pure-library" "$tmp/libpure-$mode.lib" none yes
  for language in $languages; do
   prepare_language "$language"
   case_label="$mode-$language"
   printf '#define NATIVE_VALUE 17\n' > "$tmp/foreign/value.h"
   build "$case_label-cold" "$tmp/foreign" "$tmp/foreign-$case_label" 17 no
   warm=no
   if [ "$backend" = native ] && [ "$language" = c ]; then warm=yes; fi
   build "$case_label-unchanged" "$tmp/foreign" "$tmp/foreign-$case_label" 17 "$warm"
   printf '#define NATIVE_VALUE 29\n' > "$tmp/foreign/value.h"
   build "$case_label-header" "$tmp/foreign" "$tmp/foreign-$case_label" 29 no
   printf '#define NATIVE_VALUE 17\n' > "$tmp/library/value.h"
   build_library "$case_label-static-cold" "$tmp/library" "$tmp/libforeign-$case_label.lib" 17 no
   build_library "$case_label-static-warm" "$tmp/library" "$tmp/libforeign-$case_label.lib" 17 no
   printf '#define NATIVE_VALUE 29\n' > "$tmp/library/value.h"
   build_library "$case_label-static-header" "$tmp/library" "$tmp/libforeign-$case_label.lib" 29 no
   shasum -a 256 -c "$tmp/language.sha256" > "$tmp/$case_label-source-verify.log"
   rm "$tmp/foreign-$case_label" "$tmp/libforeign-$case_label.lib" "$tmp/foreign/native.$extension" "$tmp/library/native.$extension"
   printf 'Foreign header cache: %s images/archives rebuild after header changes\n' "$case_label"
  done
  rm "$tmp/pure-$mode" "$tmp/libpure-$mode.lib"
 done
done
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
printf 'Darwin foreign header cache: unchanged supported builds reuse cache and header changes rebuild (%s; %s)\n' "$backends" "$languages"
