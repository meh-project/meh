#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: amd64_runtime_roots_test.sh COMPILER [STDLIB]}
stdlib=${2:-$root/stdlib}
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-amd64-runtime-roots.XXXXXX")
cleanup() {
	rc=$?
	if [ "$rc" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$work"
	else printf 'Runtime-root artefacts: %s\n' "$work" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run() { if ! "$@" > "$work/command.log" 2>&1; then cat "$work/command.log" >&2; exit 1; fi; }
fixture="$root/tests/toolchain/fixtures/amd64_runtime_roots"
printf '#define NATIVE_ROOTS 1\n' > "$work/native-caller.c"
cat "$fixture/caller.c" >> "$work/native-caller.c"
awk '$0=="meh_current_fp:" { found=1; print ".text\n.globl meh_current_fp" } found && /^.globl / { exit } found { print } END { if(!found) exit 1 }' "$stdlib/runtime/asm/context_linux_x86_64.s" > "$work/support.s"
printf '\n.section .note.GNU-stack,"",@progbits\n' >> "$work/support.s"
run "${AMD64_RAW_CLANG:-clang}" --target=x86_64-unknown-linux-gnu -c "$work/support.s" -o "$work/support.o"
mkdir "$work/compiler" "$work/wrapper" "$work/deny"
cp "$root"/mehc/*.meh "$work/compiler/"
cp -R "$root/mehc/compiler" "$root/mehc/script" "$root/mehc/asm" "$work/compiler/"
cp "$fixture/driver.meh" "$work/compiler/main.meh"
: > "$work/compiler/mehkfile"
run env MEH_CACHE_DIR="$work/compiler-cache" "$compiler" build "$work/compiler/main.meh" --stdlib "$stdlib" --static-runtime --static-stdlib --force -o "$work/driver"
cp -R "$stdlib" "$work/stdlib"
rm -rf "$work/stdlib/runtime"
mkdir "$work/stdlib/runtime"
cp "$fixture/runtime.meh" "$work/stdlib/runtime/runtime.meh"
printf '@mod runtime\n@inc runtime\nfn WrapperAnchor() int64 { ret 3 }\n' > "$work/wrapper/main.meh"
: > "$work/wrapper/mehkfile"
cat > "$work/deny/blocked" <<'BLOCK'
#!/bin/sh
printf '%s\n' "$0" >> "$MEH_DENIED_TOOL_LOG"
exit 97
BLOCK
chmod +x "$work/deny/blocked"
for tool in opt llc llvm-as llvm-link clang clang++ ld ld.lld; do ln -s blocked "$work/deny/$tool"; done
export MEH_CACHE_DIR="$work/cache" MEH_DENIED_TOOL_LOG="$work/denied.log"
native() {
	run env PATH="$work/deny:$PATH" LLVM_OPT="$work/deny/opt" LLVM_LLC="$work/deny/llc" MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 MEH_AMD64_PIPELINE="$pipeline" "$work/driver" "$work/wrapper/main.meh" "$work/stdlib" "$work/runtime.o" "$@"
}
execute() {
	caller=${2:-$fixture/caller.c}
	run "${AMD64_FREESTANDING_LD:-ld.lld}" -r "$1" "$work/support.o" -o "$work/combined.o"
	if [ -n "${AMD64_RAW_RUNNER:-}" ]; then run "$AMD64_RAW_RUNNER" "$work/combined.o" "$caller"
	else run "${CC:-cc}" -std=c11 -Wall -Wextra -Werror "$caller" "$work/combined.o" -o "$work/check"; run "$work/check"; fi
}
for pipeline in legacy local registers; do
	native
	execute "$work/runtime.o" "$work/native-caller.c"
	printf 'PASS whole-runtime roots and C ABI: %s\n' "$pipeline"
done
# Unreachable unsupported bodies remain absent from ordinary wrapper objects,
# but a whole-runtime request must analyse and reject them before publication.
printf '\nfn unsupportedHidden() { for value="abc" {} }\n' >> "$work/stdlib/runtime/runtime.meh"
native ordinary
reject() {
	printf 'preserve output\n' > "$work/runtime.o"; cp "$work/runtime.o" "$work/expected"
	if env PATH="$work/deny:$PATH" LLVM_OPT="$work/deny/opt" LLVM_LLC="$work/deny/llc" MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 "$work/driver" "$work/wrapper/main.meh" "$work/stdlib" "$work/runtime.o" > "$work/rejected.log" 2>&1; then cat "$work/rejected.log"; exit 1; fi
	grep -F "$1" "$work/rejected.log" > /dev/null || { cat "$work/rejected.log"; exit 1; }
	cmp "$work/expected" "$work/runtime.o"
}
reject 'native collection iteration currently requires supported hosted lists'
for declaration in '@unsafe fn runtimeRawAlloc(size:uint64) float64 { ret 1.0 }' '@unsafe fn runtimeRawAlloc(size:uint64) bool { ret false }' '@unsafe fn runtimeRawAlloc(size:[]byte) uint64 { ret 1 }' '@unsafe fn runtimeRawAlloc(size:uint64,extra:uint64) uint64 { ret size+extra }'; do
	cp "$fixture/runtime.meh" "$work/stdlib/runtime/runtime.meh"
	run ruby -e 'p=ARGV[0]; s=File.read(p); abort "missing allocator" unless s.sub!(/^@unsafe fn runtimeRawAlloc\([^\n]+$/,ARGV[1]); File.write(p,s)' "$work/stdlib/runtime/runtime.meh" "$declaration"
	reject 'native local runtime provider ABI mismatch: mehfn.runtimeRawAlloc'
done
cp "$fixture/runtime.meh" "$work/stdlib/runtime/runtime.meh"
run ruby -e 'p=ARGV[0]; s=File.read(p); abort "missing calendar provider" unless s.sub!(/^fn localYear\([^\n]+$/,"fn localYear(epoch:int64) float64 { ret 1.0 }"); File.write(p,s)' "$work/stdlib/runtime/runtime.meh"
reject 'native local runtime provider ABI mismatch: mehfn.localYear'
for entry in cancel joinTimeout; do
	cp "$fixture/runtime.meh" "$work/stdlib/runtime/runtime.meh"
	run ruby -e 'p=ARGV[0]; name=ARGV[1]; s=File.read(p); replacement="fn cancel(id:int64) bool { ret false }"; replacement="fn joinTimeout(id:int64,timeout:int64) int64 { ret timeout+id }" if name=="joinTimeout"; abort "missing task provider" unless s.sub!(/^fn #{name}\([^\n]+$/,replacement); File.write(p,s)' "$work/stdlib/runtime/runtime.meh" "$entry"
	reject "native local runtime provider ABI mismatch: mehfn.$entry"
done
[ ! -s "$work/denied.log" ] || { cat "$work/denied.log"; exit 1; }
cp "$fixture/runtime.meh" "$work/stdlib/runtime/runtime.meh"
if [ -n "${AMD64_RAW_OPT:-}" ] && [ -n "${AMD64_RAW_LLC:-}" ]; then
	run env MEH_BACKEND=llvm "$compiler" emit-ir "$work/wrapper/main.meh" --stdlib "$work/stdlib" --target linux/amd64 --runtime full --shared-runtime embedded --static-runtime --static-stdlib -O debug --force -o "$work/control.ll"
	run ruby -e 's=File.read(ARGV[0]); File.write(ARGV[1],s.gsub(/^define internal (?=[^\n]*@mehfn\.)/,"define "))' "$work/control.ll" "$work/public.ll"
	for level in 0 2; do
		passes=verify; if [ "$level" = 2 ]; then passes='default<O2>,verify'; fi
		run "$AMD64_RAW_OPT" "--passes=$passes" "$work/public.ll" -o "$work/control.bc"
		run "$AMD64_RAW_LLC" -O"$level" -filetype=obj -relocation-model=pic "$work/control.bc" -o "$work/control.o"
		execute "$work/control.o"
		printf 'PASS whole-runtime C ABI: LLVM O%s\n' "$level"
	done
fi
