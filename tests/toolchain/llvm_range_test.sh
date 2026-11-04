#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: llvm_range_test.sh COMPILER [STDLIB]}
stdlib=${2:-$root/stdlib}
opt=${LLVM_OPT:?Set LLVM_OPT for the range regression control}
llc=${LLVM_LLC:?Set LLVM_LLC for the range regression control}
tmp=$(mktemp -d /tmp/meh-llvm-ranges.XXXXXX)
cleanup() { result=$?; if [ "$result" = 0 ]; then rm -rf "$tmp"; else printf 'LLVM range artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run() { if ! "$@" > "$tmp/command.log" 2>&1; then cat "$tmp/command.log" >&2; exit 1; fi; }
range_timeout=$(command -v gtimeout || command -v timeout || true)
[ -n "$range_timeout" ] || { printf 'A timeout utility is required\n' >&2; exit 1; }
case "$(uname -s):$(uname -m)" in
	Darwin:*) target=darwin/amd64 ;;
	Linux:x86_64) target=linux/amd64 ;;
	*) printf 'An amd64 or Rosetta execution host is required\n' >&2; exit 1 ;;
esac
run env MEH_BACKEND=llvm "$compiler" emit-ir "$root/tests/toolchain/fixtures/llvm_ranges/main.meh" --stdlib "$stdlib" --target "$target" --freestanding --runtime minimal --force -o "$tmp/control.ll"
for level in 0 2; do
	run "$opt" "--passes=default<O$level>" "$tmp/control.ll" -o "$tmp/control.bc"
	run "$llc" -filetype=obj "$tmp/control.bc" -o "$tmp/control.o"
	case "$target" in
		darwin/amd64) run /usr/bin/clang -arch x86_64 "$root/tests/toolchain/fixtures/llvm_ranges/driver.c" "$tmp/control.o" -o "$tmp/probe" ;;
		linux/amd64) run "${CC:-cc}" "$root/tests/toolchain/fixtures/llvm_ranges/driver.c" "$tmp/control.o" -o "$tmp/probe" ;;
	esac
	run "$range_timeout" -k 2 30 "$tmp/probe"
	grep -Fxq 'LLVM typed ranges and omitted post clauses passed' "$tmp/command.log"
done
printf 'LLVM range regression controls passed at O0 and O2\n'
