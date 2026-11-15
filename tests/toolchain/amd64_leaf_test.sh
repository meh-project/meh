#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: amd64_leaf_test.sh COMPILER [STDLIB]}
stdlib=${2:-$root/stdlib}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-amd64-leaf-test.XXXXXX")
cleanup() {
	result=$?
	if [ "$result" = 0 ]; then rm -rf "$tmp"; else printf 'AMD64 leaf artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run() { if ! "$@" > "$tmp/command.log" 2>&1; then cat "$tmp/command.log" >&2; exit 1; fi; }
leaf_timeout=$(command -v gtimeout || command -v timeout || true)
[ -n "$leaf_timeout" ] || { printf 'A timeout utility is required for loop execution controls\n' >&2; exit 1; }
execute() { run "$leaf_timeout" -k 2 30 "$@"; }
mkdir "$tmp/no-tools" "$tmp/poison" "$tmp/poison/bin"
cat > "$tmp/poison/bin/tool" <<'SH'
#!/bin/sh
printf '%s\n' "$0" >> "$AMD64_LEAF_TOOL_LOG"
exit 91
SH
chmod +x "$tmp/poison/bin/tool"
for tool in clang clang++ opt llc llvm-mc llvm-ar llvm-strip llvm-objcopy llvm-readobj llvm-readelf llvm-nm ld.lld ld64.lld; do ln -s tool "$tmp/poison/bin/$tool"; done
export AMD64_LEAF_TOOL_LOG="$tmp/tools.log"
cp "$root/tests/toolchain/fixtures/amd64_leaf/main.meh" "$tmp/main.meh"
export MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 MEH_CACHE_DIR="$tmp/cache"
native() {
	run env PATH="$tmp/no-tools" MEH_LLVM_PREFIX="$tmp/poison" CC="$tmp/missing-cc" CXX="$tmp/missing-cxx" AS="$tmp/missing-as" LD="$tmp/missing-ld" STRIP="$tmp/missing-strip" OBJCOPY="$tmp/missing-objcopy" \
		"$compiler" build "$tmp/main.meh" --stdlib "$stdlib" --target "$1" --linker "$tmp/missing-linker" --force -o "$tmp/leaf.o"
	[ ! -s "$tmp/tools.log" ] || { cat "$tmp/tools.log" >&2; exit 1; }
}
for target in darwin/amd64 linux/amd64 freebsd/amd64 netbsd/amd64 openbsd/amd64; do
	native "$target"
	case "$target" in
		darwin/amd64) cp "$tmp/leaf.o" "$tmp/macho.o" ;;
		linux/amd64) cp "$tmp/leaf.o" "$tmp/elf.o" ;;
	esac
done
case "$(uname -s):$(uname -m)" in
	Darwin:*) native darwin/amd64; cmp "$tmp/macho.o" "$tmp/leaf.o"; run /usr/bin/clang -arch x86_64 "$root/tests/toolchain/fixtures/amd64_leaf/driver.c" "$root/tests/toolchain/fixtures/amd64_leaf/registers.S" "$tmp/leaf.o" -Wl,-dead_strip -o "$tmp/probe"; execute "$tmp/probe" ;;
	Linux:x86_64) native linux/amd64; run "${CC:-cc}" "$root/tests/toolchain/fixtures/amd64_leaf/driver.c" "$root/tests/toolchain/fixtures/amd64_leaf/registers.S" "$tmp/leaf.o" -o "$tmp/probe"; execute "$tmp/probe" ;;
	*) printf 'AMD64 leaf objects emitted; matching execution host remains required\n' ;;
esac
if [ -n "${AMD64_LEAF_CONTROL_COMPILER:-}" ]; then
	control_opt=${AMD64_LEAF_CONTROL_OPT:?Set AMD64_LEAF_CONTROL_OPT for the independent LLVM control}
	control_llc=${AMD64_LEAF_CONTROL_LLC:?Set AMD64_LEAF_CONTROL_LLC for the independent LLVM control}
	case "$(uname -s):$(uname -m)" in
		Darwin:*) control_target=darwin/amd64 ;;
		Linux:x86_64) control_target=linux/amd64 ;;
		*) printf 'Independent LLVM execution control needs an amd64 or Rosetta host\n' >&2; exit 1 ;;
	esac
	# Scalar IR without hosted startup isolates expression semantics from the
	# runtime and stack-growth gates which this bounded subset cannot cover.
	# Optimisation removes the proven-nonzero literal division traps.
	run env MEH_BACKEND=llvm "$AMD64_LEAF_CONTROL_COMPILER" emit-ir "$tmp/main.meh" --stdlib "$stdlib" --target "$control_target" --freestanding --runtime minimal --force -o "$tmp/control.ll"
	run "$control_opt" '--passes=default<O2>' "$tmp/control.ll" -o "$tmp/control.bc"
	run "$control_llc" -filetype=obj "$tmp/control.bc" -o "$tmp/control.o"
	case "$control_target" in
		darwin/amd64) run /usr/bin/clang -arch x86_64 '-DLEAF_PREFIX="_mehfn.leaf."' -DLEAF_FLAG_SYMBOL=_mehfn.leaf.CallFlag "$root/tests/toolchain/fixtures/amd64_leaf/driver.c" "$root/tests/toolchain/fixtures/amd64_leaf/registers.S" "$tmp/control.o" -Wl,-dead_strip -o "$tmp/control" ;;
		linux/amd64) run "${CC:-cc}" '-DLEAF_PREFIX="mehfn.leaf."' -DLEAF_FLAG_SYMBOL=mehfn.leaf.CallFlag "$root/tests/toolchain/fixtures/amd64_leaf/driver.c" "$root/tests/toolchain/fixtures/amd64_leaf/registers.S" "$tmp/control.o" -Wl,--gc-sections -o "$tmp/control" ;;
	esac
	execute "$tmp/control"
	printf 'Independent LLVM leaf expression and ABI control passed\n'
fi
reject() {
	expected=$1
	printf 'keep existing output\n' > "$tmp/leaf.o"
	cp "$tmp/leaf.o" "$tmp/expected"
	if "$compiler" build "$tmp/main.meh" --stdlib "$stdlib" --target linux/amd64 --force -o "$tmp/leaf.o" > "$tmp/reject.log" 2>&1; then cat "$tmp/reject.log" >&2; exit 1; fi
	grep -Fq "$expected" "$tmp/reject.log" || { cat "$tmp/reject.log" >&2; exit 1; }
	cmp "$tmp/expected" "$tmp/leaf.o"
}
printf 'fn Exported(a:int64,b:int64) int64 { ret a / b }\n' > "$tmp/main.meh"
reject 'checked integer division requires native runtime diagnostics'
grep -Fq 'main.meh:1:1: error: amd64-native:' "$tmp/reject.log"
printf 'fn Exported(a:int64) int64 { ret a %% 0 }\n' > "$tmp/main.meh"
reject 'checked integer division requires native runtime diagnostics'
printf 'fn hidden(a:int64) int64 { ret hidden(a) }\nfn Exported(a:int64) int64 { ret hidden(a) }\n' > "$tmp/main.meh"
reject 'recursive calls require runtime stack growth'
printf 'fn first(a:int64) int64 { ret second(a) }\nfn second(a:int64) int64 { ret first(a) }\nfn Exported(a:int64) int64 { ret first(a) }\n' > "$tmp/main.meh"
reject 'recursive calls require runtime stack growth'
cat > "$tmp/main.meh" <<'MEH'
fn weighted(a:uint64,b:uint64,c:uint64,d:uint64,e:uint64,f:uint64,g:uint64,h:uint64) uint64 { ret a + (b << 1) + (c << 2) + (d << 3) + (e << 4) + (f << 5) + (g << 6) + (h << 7) }
fn Exported(a:uint64,b:uint64,c:uint64,d:uint64,e:uint64,f:uint64,g:uint64,h:uint64) uint64 { ret 1 + weighted(a,b,c,d,e,f,g,h) }
MEH
reject 'generated call chain exceeds the scalar stack bound'
grep -Fq 'main.meh:2:1: error: amd64-native:' "$tmp/reject.log"
printf 'extern fn foreign(a:int64) int64\nfn Exported(a:int64) int64 { unsafe { ret foreign(a) } }\n' > "$tmp/main.meh"
reject 'foreign calls require freestanding basic or minimal mode'
printf 'fn Exported(a:string) string { ret a }\n' > "$tmp/main.meh"
reject 'parameter requires a supported scalar type'
cp "$root/tests/toolchain/fixtures/amd64_leaf/defer.meh" "$tmp/main.meh"
case "$(uname -s):$(uname -m)" in
	Darwin:*) native darwin/amd64; run /usr/bin/clang -arch x86_64 "$root/tests/toolchain/fixtures/amd64_leaf/defer.c" "$tmp/leaf.o" -o "$tmp/defer"; execute "$tmp/defer" ;;
	Linux:x86_64) native linux/amd64; run "${CC:-cc}" "$root/tests/toolchain/fixtures/amd64_leaf/defer.c" "$tmp/leaf.o" -o "$tmp/defer"; execute "$tmp/defer" ;;
esac
{
	printf 'fn Exported() int64 {\n'
	leaf_local=0
	while [ "$leaf_local" -lt 30 ]; do printf 'value%s:int64 = %s\n' "$leaf_local" "$leaf_local"; leaf_local=$((leaf_local + 1)); done
	printf 'ret value29 }\n'
} > "$tmp/main.meh"
cat > "$tmp/edge.c" <<'C'
#include <stdint.h>
#ifdef __APPLE__
extern int64_t edge(void) __asm__("_leaf.Exported");
#else
extern int64_t edge(void) __asm__("leaf.Exported");
#endif
int main(void) { return edge() != 29; }
C
case "$(uname -s):$(uname -m)" in
	Darwin:*) native darwin/amd64; run /usr/bin/clang -arch x86_64 "$tmp/edge.c" "$tmp/leaf.o" -o "$tmp/edge"; execute "$tmp/edge" ;;
	Linux:x86_64) native linux/amd64; run "${CC:-cc}" "$tmp/edge.c" "$tmp/leaf.o" -o "$tmp/edge"; execute "$tmp/edge" ;;
esac
sed 's/ret value29/ret value29 + 1/' "$tmp/main.meh" > "$tmp/expression-bound.meh"
cp "$tmp/expression-bound.meh" "$tmp/main.meh"
reject 'expression exceeds the scalar frame bound'
{
	printf 'fn Exported() int64 {\n'
	leaf_local=0
	while [ "$leaf_local" -le 30 ]; do printf 'value%s:int64 = %s\n' "$leaf_local" "$leaf_local"; leaf_local=$((leaf_local + 1)); done
	printf 'ret value30 }\n'
} > "$tmp/main.meh"
reject 'locals exceed the scalar frame bound'
printf 'mut value:int64 = 1 / 0\nfn Exported(a:int64) int64 { ret a }\n' > "$tmp/main.meh"
reject 'module global requires a constant scalar initialiser'
printf 'fn main() {}\n' > "$tmp/main.meh"
reject 'requires a scalar library'
printf 'fn Exported() int64 { ret 1 }\n' > "$tmp/main.meh"
if MEH_BACKEND_OBJECT_ONLY=0 "$compiler" build "$tmp/main.meh" --stdlib "$stdlib" --target linux/amd64 > "$tmp/reject.log" 2>&1; then exit 1; fi
grep -Fq 'requires MEH_BACKEND_OBJECT_ONLY=1' "$tmp/reject.log"
if "$compiler" emit-ir "$tmp/main.meh" --stdlib "$stdlib" --target linux/amd64 > "$tmp/reject.log" 2>&1; then exit 1; fi
grep -Fq 'native objects, not LLVM IR' "$tmp/reject.log"
if "$compiler" build "$tmp/main.meh" --stdlib "$stdlib" --target darwin/arm64 > "$tmp/reject.log" 2>&1; then exit 1; fi
grep -Fq 'requires an amd64' "$tmp/reject.log"
if [ -n "${AMD64_LEAF_ELF_OUTPUT:-}" ]; then cp "$tmp/elf.o" "$AMD64_LEAF_ELF_OUTPUT"; fi
printf 'AMD64 leaf native objects, execution, tool independence and rejection controls passed\n'
