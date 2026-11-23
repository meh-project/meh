#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?fresh compiler required}
stdlib=${2:-$root/stdlib}
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-amd64-globals.XXXXXX")
cleanup() { result=$?; if [ "$result" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$work"; else printf 'Global artefacts: %s\n' "$work" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run() { if ! "$@" > "$work/command.log" 2>&1; then cat "$work/command.log" >&2; exit 1; fi; }
mkdir -p "$work/deny/bin"
cat > "$work/deny/bin/blocked" <<'DENY'
#!/bin/sh
printf '%s\n' "$0" >> "$AMD64_GLOBALS_TOOL_LOG"
exit 97
DENY
chmod +x "$work/deny/bin/blocked"
for tool in opt llc llvm-as llvm-link llvm-extract clang clang++ ld ld.lld llvm-strip; do ln -s blocked "$work/deny/bin/$tool"; done
export AMD64_GLOBALS_TOOL_LOG="$work/tools.log"
build_native() (
	target=$1; object_only=$2; shift 2
	run env PATH="$work/deny/bin:$PATH" MEH_LLVM_PREFIX="$work/deny" MEH_BACKEND=amd64-native \
		MEH_BACKEND_OBJECT_ONLY="$object_only" MEH_AMD64_PIPELINE="$pipeline" MEH_CACHE_DIR="$work/cache" \
		"$compiler" build --stdlib "$stdlib" --target "$target" --strip never --force "$@"
	if grep -Eq 'generating LLVM IR|optimising LLVM IR' "$work/command.log"; then
		cat "$work/command.log" >&2
		exit 1
	fi
)
mkdir "$work/object" "$work/executable" "$work/cases"
cp "$root/tests/toolchain/fixtures/amd64_globals.meh" "$work/object/main.meh"
cp "$work/object/main.meh" "$work/executable/main.meh"
printf '\nfn main() int64 { first = Check(); if first != 0 { ret first }; ret Check() }\n' >> "$work/executable/main.meh"
cat > "$work/driver.c" <<'C'
#include <stdint.h>
extern int64_t globals_Get(void) __asm__("globals.Get");
extern void globals_Set(int64_t) __asm__("globals.Set");
extern int64_t globals_Check(void) __asm__("globals.Check");
int main(void) {
 if (globals_Get() != -73 || globals_Check() || globals_Check()) return 10;
 globals_Set(INT64_MIN); if (globals_Get() != INT64_MIN) return 11;
 globals_Set(INT64_MAX); if (globals_Get() != INT64_MAX) return 12;
 return 0;
}
C
darwin=0
if [ "$(uname -s)" = Darwin ]; then
	darwin=1
	sed 's/__asm__("globals\./__asm__("_globals./g' "$work/driver.c" > "$work/darwin-driver.c"
fi
for pipeline in legacy local registers; do
	mkdir "$work/$pipeline"
	build_native linux/amd64 1 "$work/object/main.meh" -o "$work/$pipeline/globals.o"
	build_native linux/amd64 '' "$work/executable/main.meh" -o "$work/$pipeline/image"
	run ruby "$root/tests/toolchain/fixtures/amd64_globals_metadata.rb" "$work/$pipeline/image" "$work/$pipeline/globals.o"
	if [ -n "${AMD64_GLOBALS_RUNNER:-}" ]; then run "$AMD64_GLOBALS_RUNNER" "$work/$pipeline/image" "$work/$pipeline/globals.o" "$work/driver.c"
	elif [ "$(uname -s):$(uname -m)" = Linux:x86_64 ]; then
		run "${CC:-cc}" -Wall -Wextra -Werror "$work/driver.c" "$work/$pipeline/globals.o" -o "$work/driver"; run "$work/driver"; run "$work/$pipeline/image"
	else printf 'Linux amd64 or AMD64_GLOBALS_RUNNER required\n' >&2; exit 1
	fi
	if [ "$darwin" = 1 ]; then
		mkdir "$work/$pipeline/globals-darwin"
		build_native darwin/amd64 1 "$work/object/main.meh" -o "$work/$pipeline/globals-darwin/globals.o"
		run /usr/bin/otool -l "$work/$pipeline/globals-darwin/globals.o"
		awk '$1=="sectname" { section=$2 }
		     section=="__data" && $1=="flags" && $2 ~ /^0x0+$/ { data=1 }
		     section=="__bss" && $1=="flags" && $2 ~ /^0x0*1$/ { bss=1 }
		     END { exit !(data && bss) }' "$work/command.log" || { cat "$work/command.log" >&2; exit 1; }
		run /usr/bin/clang -arch x86_64 -Wl,-dead_strip -Wall -Wextra -Werror "$work/darwin-driver.c" "$work/$pipeline/globals-darwin/globals.o" -o "$work/driver"
		run /usr/bin/arch -x86_64 "$work/driver"
		build_native darwin/amd64 '' "$work/executable/main.meh" -o "$work/$pipeline/macos"
		run /usr/bin/arch -x86_64 "$work/$pipeline/macos"
	fi
done
printf 'Native amd64 globals: all pipelines, executable and C object calls pass\n'
execute() {
	if [ -n "${AMD64_GLOBALS_RUNNER:-}" ]; then run "$AMD64_GLOBALS_RUNNER" "$1"
	else run "$1"
	fi
}
# Isolate the data-only and BSS-only layouts, including the default module.
for spec in signed unsigned bool zero real single single-zero negative-zero product division bitwise unsigned-division unsigned-negative signed-shift wrap; do
	case "$spec" in
		signed) declaration='mut state:int64 = (-9223372036854775808)'; check='if state != -9223372036854775808 { ret 1 }; state = 9223372036854775807; if state != 9223372036854775807 { ret 2 }';;
		unsigned) declaration='mut state:uint64 = (18446744073709551615)'; check='if state != 18446744073709551615 { ret 1 }; state += 1; if state != 0 { ret 2 }';;
		bool) declaration='mut state:bool = (true)'; check='if !state { ret 1 }; state = false; if state { ret 2 }';;
		zero) declaration='mut state:bool'; check='if state { ret 1 }; state = true; if !state { ret 2 }';;
		real) declaration='mut state:float64=1.0000000000000002'; check='if state!=1.0000000000000002 { ret 1 }; state=2; state/=2; if state!=1.0 { ret 2 }';;
		single) declaration='mut state:float32=16777217.0'; check='if state!=16777217.0 { ret 1 }; state=float32(16777217.0); if state!=16777216.0 { ret 2 }; state+=float32(1.0); if state!=16777217.0 { ret 3 }';;
		single-zero) declaration='mut state:float32'; check='if state!=0.0 { ret 1 }; state=16777217.0; if state!=16777217.0 { ret 2 }';;
		negative-zero) declaration='mut state:float64=-0.0'; check='if 1.0/state!=inf(-1) { ret 1 }; state=0.0; if 1.0/state!=inf(1) { ret 2 }';;
		product) declaration='mut state:int64=1024 * 1024'; check='if state!=1048576 { ret 1 }';;
		division) declaration='mut state:int64=(-97 / 7) % 5'; check='if state!= -3 { ret 1 }';;
		bitwise) declaration='mut state:int64=((85 & 15) | 128) ^ 3'; check='if state!=134 { ret 1 }';;
		unsigned-division) declaration='const Upper:uint64=18446744073709551615; mut state:uint64=Upper / 3'; check='if state!=6148914691236517205 or Upper % 3!=0 { ret 1 }';;
		unsigned-negative) declaration='mut state:uint64= -1'; check='if state!=18446744073709551615 { ret 1 }; state+=1; if state!=0 { ret 2 }';;
		signed-shift) declaration='mut state:int64=(-9223372036854775808) >> 63'; check='if state!= -1 { ret 1 }';;
		wrap) declaration='mut state:int64=9223372036854775807 + 1'; check='if state!= -9223372036854775808 { ret 1 }';;

	esac
	printf '%s\nfn main() int64 { %s; ret 0 }\n' "$declaration" "$check" > "$work/cases/case.meh"
	for pipeline in legacy local registers; do
		build_native linux/amd64 '' "$work/cases/case.meh" -o "$work/case"
		execute "$work/case"; execute "$work/case"
		if [ "$darwin" = 1 ]; then
			build_native darwin/amd64 '' "$work/cases/case.meh" -o "$work/macos-case"
			run /usr/bin/arch -x86_64 "$work/macos-case"; run /usr/bin/arch -x86_64 "$work/macos-case"
		fi
	done
done
# Reuse source/output/cache paths: recompilation must use the current literal.
for value in 3 9; do
	printf 'mut state:int64 = %s\nfn main() int64 { if state != %s { ret 1 }; state = 7; ret 0 }\n' "$value" "$value" > "$work/cases/case.meh"
	run env PATH="$work/deny/bin:$PATH" MEH_LLVM_PREFIX="$work/deny" MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY= MEH_CACHE_DIR="$work/cache" "$compiler" build "$work/cases/case.meh" --stdlib "$stdlib" --target linux/amd64 --strip never -o "$work/case"
	execute "$work/case"
done
for declaration in 'mut unused:int64 = 1 / 0' 'mut unused:bool = helper() == 2' 'mut unused:[]int64 = [1]' 'mut unused:int64 = helper()' 'mut unused:float64 = helper()' 'mut unused:float32 = float32(1.0)' 'mut unused:string = "owned"'; do
	printf '%s\nfn helper() int64 { ret 2 }\nfn main() {}\n' "$declaration" > "$work/cases/reject.meh"
	printf 'preserve output\n' > "$work/rejected"; cp "$work/rejected" "$work/expected"
	if env PATH="$work/deny/bin:$PATH" MEH_LLVM_PREFIX="$work/deny" MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY= MEH_CACHE_DIR="$work/cache" "$compiler" build "$work/cases/reject.meh" --stdlib "$stdlib" --target linux/amd64 --force -o "$work/rejected" > "$work/reject.log" 2>&1; then cat "$work/reject.log" >&2; exit 1; fi
	grep -Eq 'module global requires|requires a constant value' "$work/reject.log" || { cat "$work/reject.log" >&2; exit 1; }
	cmp "$work/expected" "$work/rejected"
done
test ! -s "$work/tools.log" || { cat "$work/tools.log" >&2; exit 1; }
if [ -n "${MEH_TEST_LLVM_COMPILER:-}" ] && [ -n "${AMD64_GLOBALS_OPT:-}" ] && [ -n "${AMD64_GLOBALS_LLC:-}" ]; then
	mkdir "$work/llvm"
	run env MEH_BACKEND=llvm MEH_CACHE_DIR="$work/cache" "$MEH_TEST_LLVM_COMPILER" emit-ir "$work/object/main.meh" --stdlib "$stdlib" --target linux/amd64 --freestanding --runtime minimal --force -o "$work/llvm/control.ll"
	run "$AMD64_GLOBALS_OPT" '--passes=default<O2>' "$work/llvm/control.ll" -o "$work/llvm/control.bc"
	run "$AMD64_GLOBALS_LLC" -filetype=obj "$work/llvm/control.bc" -o "$work/llvm/globals.o"
	sed 's/"globals\./"mehfn.globals./g' "$work/driver.c" > "$work/llvm/driver.c"
	if [ -n "${AMD64_GLOBALS_RUNNER:-}" ]; then run "$AMD64_GLOBALS_RUNNER" "$work/legacy/image" "$work/llvm/globals.o" "$work/llvm/driver.c"
	else run "${CC:-cc}" -Wall -Wextra -Werror "$work/llvm/driver.c" "$work/llvm/globals.o" -o "$work/driver"; run "$work/driver"
	fi
	printf 'Independent LLVM global semantics control passes\n'
fi
printf 'Native amd64 globals: isolated layouts, fresh process state, current initialisers and rejection controls pass\n'
for target in netbsd/amd64 openbsd/amd64; do
	printf 'preserve output\n' > "$work/rejected"; cp "$work/rejected" "$work/expected"
	if env MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 MEH_CACHE_DIR="$work/cache" "$compiler" build "$work/object/main.meh" --stdlib "$stdlib" --target "$target" --force -o "$work/rejected" > "$work/reject.log" 2>&1; then cat "$work/reject.log" >&2; exit 1; fi
	grep -Fq 'module globals require amd64 ELF or Mach-O output' "$work/reject.log" || { cat "$work/reject.log" >&2; exit 1; }
	cmp "$work/expected" "$work/rejected"
done
printf '@inc strings\nmut unused:int64 = 1\nfn Get() int64 { ret unused }\n' > "$work/object/import.meh"
# Keep the imported library separate from the ordinary fixtures.
mkdir "$work/import"
mv "$work/object/import.meh" "$work/import/main.meh"
printf 'preserve output\n' > "$work/rejected"; cp "$work/rejected" "$work/expected"
if env MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 MEH_CACHE_DIR="$work/cache" "$compiler" build "$work/import/main.meh" --stdlib "$stdlib" --target linux/amd64 --force -o "$work/rejected" > "$work/reject.log" 2>&1; then cat "$work/reject.log" >&2; exit 1; fi
grep -Fq 'global imports require native module initialisation' "$work/reject.log" || { cat "$work/reject.log" >&2; exit 1; }
cmp "$work/expected" "$work/rejected"
printf 'Native amd64 globals: platform and imported-library boundaries pass\n'
if [ "$darwin" = 1 ]; then printf 'Native macOS amd64 writable and zero-fill globals passed on Rosetta\n'; fi
