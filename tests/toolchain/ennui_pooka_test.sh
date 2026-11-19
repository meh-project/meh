#!/usr/bin/env bash
set -euo pipefail
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${MEH_COMPILER:-${1:-"$root/mehc/mehc"}}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-ennui-pooka.XXXXXX")
cleanup() {
	status=$?
	if (( status == 0 )); then rm -rf "$tmp"; else printf 'Ennui POOKA test artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
timeout_bin=$(command -v gtimeout || command -v timeout)
find_tool() {
	command -v "$1" || {
		for prefix in /opt/homebrew/opt/llvm /usr/local/opt/llvm /usr/lib/llvm-23; do
			if [[ -x $prefix/bin/$1 ]]; then printf '%s\n' "$prefix/bin/$1"; return; fi
		done
		return 1
	}
}
run_build() {
	local log=$1; shift
ruby "$root/tests/toolchain/localise_compiler_fixture.rb" "$tmp/unit"
	if ! "$timeout_bin" -k 5 180 "$compiler" build "$@" --stdlib "$root/stdlib" > "$log" 2>&1; then
		cat "$log" >&2; return 1
	fi
}
expect_failure() {
	local label=$1 message=$2; shift 2
	if "$timeout_bin" -k 5 60 "$compiler" build "$@" --stdlib "$root/stdlib" > "$tmp/$label.log" 2>&1; then
		printf 'Unexpected success: %s\n' "$label" >&2; exit 1
	fi
	grep -F -- "$message" "$tmp/$label.log"
}
export MEH_CACHE_DIR=$tmp/cache
mkdir "$tmp/unit"
cp "$root/mehc/pooka_elf.meh" "$tmp/unit/pooka_elf.meh"
cp "$root/tests/toolchain/fixtures/ennui_pooka/elf_unit.meh" "$tmp/unit/main.meh"
"$(find_tool llvm-mc)" --triple=aarch64-none-elf --mcpu=cortex-a76 --filetype=obj \
	"$root/tests/toolchain/fixtures/ennui_pooka/relocations.s" -o "$tmp/reference.o"
for backend in '' llvm; do
	name=${backend:-native}
	MEH_BACKEND=$backend run_build "$tmp/$name.log" "$tmp/unit" --runtime full --static-runtime --static-stdlib --opt=balanced -o "$tmp/$name"
	MEH_LEAK=1 "$timeout_bin" -k 5 60 "$tmp/$name" "$tmp/reference.o" > "$tmp/$name.stdout" 2> "$tmp/$name.stderr"
	grep -Fx 'POOKA ELF adapter checks passed' "$tmp/$name.stdout"
	printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected-leaks"
	cmp "$tmp/expected-leaks" "$tmp/$name.stderr"
done
run_build "$tmp/mld.log" "$root/tools/mld/main.meh" --static-runtime --static-stdlib --opt=balanced -o "$tmp/mld"
# These instruction and intermediate-object checks exercise the LLVM producer.
# arm64_native_freestanding_test.sh covers execution under native selection.
export MEH_BACKEND=llvm
for value in 42 1234605616436508552; do
	printf 'fn Entry() int64 { ret %s }\n' "$value" > "$tmp/entry.meh"
	options=("$tmp/entry.meh" --target ennui/arm64 --cpu cortex-a76 --runtime none --opt=balanced)
	run_build "$tmp/object-$value.log" "${options[@]}" --format pooka --verbose -o "$tmp/object-$value"
	identity=$(shasum -a 256 "$tmp/object-$value.pook" | awk '{print $1}')
	"$tmp/mld" --format encl3 --entry mehfn.Entry --abi 2 --build-id "$identity" -o "$tmp/linked-$value.encl" "$tmp/object-$value.pook"
	if [[ $value == 42 ]]; then
		run_build "$tmp/direct-$value.log" "${options[@]}" -o "$tmp/direct-$value"
	else
		run_build "$tmp/direct-$value.log" "${options[@]}" --format encl3 -o "$tmp/direct-$value"
	fi
	cmp "$tmp/linked-$value.encl" "$tmp/direct-$value.encl"
	ruby "$root/tests/toolchain/fixtures/ennui_pooka/verify_encl.rb" "$tmp/direct-$value.encl" "$value" encl3 "$tmp/object-$value.pook"
	run_build "$tmp/legacy-$value.log" "${options[@]}" --format encl -o "$tmp/legacy-$value"
	"$tmp/mld" --entry mehfn.Entry --abi 2 -o "$tmp/legacy-linked-$value.encl" "$tmp/object-$value.pook"
	cmp "$tmp/legacy-$value.encl" "$tmp/legacy-linked-$value.encl"
	ruby "$root/tests/toolchain/fixtures/ennui_pooka/verify_encl.rb" "$tmp/legacy-$value.encl" "$value" encl
	grep -q -- '-filetype=obj' "$tmp/object-$value.log"
	if grep -E '/(llvm-mc|clang|ld|ld.lld)( |$)' "$tmp/object-$value.log"; then
		echo 'POOKA output invoked an assembler or system linker' >&2; exit 1
	fi
done
mkdir "$tmp/constant"
cp "$root/tests/toolchain/fixtures/ennui_pooka/constant."* "$tmp/constant/"
for format in pooka encl3; do
	run_build "$tmp/constant-$format.log" "$tmp/constant/constant.meh" --target ennui/arm64 --cpu cortex-a76 --runtime none --format "$format" --opt=balanced -o "$tmp/constant-$format"
done
ruby "$root/tests/toolchain/fixtures/ennui_pooka/verify_encl.rb" "$tmp/constant-encl3.encl" embedded encl3 "$tmp/constant-pooka.pook"
# Mutable definitions must use direct image-relative DATA/BSS accesses, not
# GOT relocations or loader patches to executable instructions.
for format in pooka encl3; do
	run_build "$tmp/mutable-$format.log" "$root/tests/toolchain/fixtures/ennui_pooka/mutable.meh" --target ennui/arm64 --cpu cortex-a76 --runtime none --entry mehfn.Entry --format "$format" --opt=balanced -o "$tmp/mutable-$format"
done
ruby "$root/tests/toolchain/fixtures/ennui_pooka/verify_encl.rb" "$tmp/mutable-encl3.encl" mutable encl3 "$tmp/mutable-pooka.pook"
# The generic CPU default remains functional, independently of Cortex-A76.
run_build "$tmp/generic.log" "$tmp/entry.meh" --target ennui/arm64 --opt=balanced -o "$tmp/generic"
ruby "$root/tests/toolchain/fixtures/ennui_pooka/verify_encl.rb" "$tmp/generic.encl" "$value" encl3
cp "$tmp/direct-42.encl" "$tmp/keep-encl.encl"
expect_failure existing-encl 'exists' "${options[@]}" -o "$tmp/keep-encl"
cmp "$tmp/direct-42.encl" "$tmp/keep-encl.encl"
# A rejected build must preserve an existing object, including without --force.
cp "$tmp/object-42.pook" "$tmp/keep.pook"
expect_failure existing 'exists' "${options[@]}" --format pooka -o "$tmp/keep"
cmp "$tmp/object-42.pook" "$tmp/keep.pook"
expect_failure hosted "requires target 'ennui/arm64'" "$tmp/entry.meh" --format pooka -o "$tmp/rejected"
expect_failure hosted-encl3 "requires target 'ennui/arm64'" "$tmp/entry.meh" --format encl3 -o "$tmp/rejected"
expect_failure runtime 'POOKA requires --runtime none' "${options[@]}" --runtime full --format pooka -o "$tmp/rejected"
expect_failure debug 'debug information is not yet supported' "${options[@]}" --format pooka --debug-info -o "$tmp/rejected"
[[ ! -e $tmp/rejected.pook && ! -e $tmp/rejected.encl ]] || exit 1
printf 'Ennui POOKA compilation and ENCL linking pass\n'
