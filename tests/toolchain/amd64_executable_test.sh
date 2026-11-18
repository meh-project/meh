#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?fresh compiler path required}
stdlib=${2:-$root/stdlib}
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-amd64-executable.XXXXXX")
cleanup() { result=$?; if [ "$result" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$work"; else printf 'Executable artefacts: %s\n' "$work" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir -p "$work/deny/bin" "$work/cases"
cat > "$work/deny/bin/blocked" <<'SH'
#!/bin/sh
printf '%s\n' "$0" >> "$MEH_TOOL_LOG"
exit 97
SH
chmod +x "$work/deny/bin/blocked"
for tool in opt llc llvm-as llvm-link llvm-extract clang clang++ ld ld.lld llvm-strip; do ln -s blocked "$work/deny/bin/$tool"; done
export MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY= MEH_LLVM_PREFIX="$work/deny"
export MEH_TOOL_LOG="$work/tools.log" MEH_CACHE_DIR="$work/cache"
export PATH="$work/deny/bin:$PATH"
run() { if ! "$@" > "$work/command.log" 2>&1; then cat "$work/command.log" >&2; exit 1; fi; }
cat > "$work/cases/calls.meh" <<'MEH'
fn weighted(a:int64,b:int64,c:int64,d:int64,e:int64,f:int64,g:int64,h:int64) int64
{
	total:int64 = 0
	for i = 0; i < 3; i += 1 { total += a + b + c + d + e + f + g + h }
	ret total
}
fn floating(a:float64,b:float64,c:float64,d:float64,e:float64,f:float64,g:float64,h:float64) float64
{
	total:float64 = 0
	for i = 0; i < 3; i += 1 { total += a + b + c + d + e + f + g + h }
	ret total
}
fn unused() string { ret "must not be emitted" }
fn main() int64
{
	if weighted(1,2,3,4,5,6,7,8) != 108 { ret 31 }
	if floating(1.0,2.0,3.0,4.0,5.0,6.0,7.0,8.0) != 108.0 { ret 32 }
	ret 73
}
MEH
cat > "$work/cases/void.meh" <<'MEH'
fn helper() int64
{
	value:int64 = 70
	for i = 0; i < 3; i += 1 { value += 1 }
	ret value
}
fn main() { helper() }
MEH
printf '@mod named\nfn main() int64 { ret -1 }\n' > "$work/cases/named.meh"
printf 'fn main() int64 { ret 0x100000001 }\n' > "$work/cases/wide.meh"
for pipeline in legacy local registers; do
	export MEH_AMD64_PIPELINE="$pipeline"
	for spec in calls:73 void:0 named:255 wide:1; do
		name=${spec%:*}; expected=${spec#*:}; image="$work/$name-$pipeline"
		run "$compiler" build "$work/cases/$name.meh" --stdlib "$stdlib" --target linux/amd64 --strip never --force -o "$image"
		test -x "$image"
		run ruby - "$image" <<'RUBY'
data=File.binread(ARGV.fetch(0))
raise 'not static ELF64 amd64 EXEC' unless data[0,7]=="\x7fELF\x02\x01\x01" && data[16,8].unpack('v2V')==[2,62,1]
entry,phoff=data[24,16].unpack('Q<2');size,count=data[54,4].unpack('v2');raise 'bad program table' unless size==56 && count>0
loads=[];stack=false
count.times do |n|
 type,flags,off,va,pa,files,mem,align=data[phoff+n*size,56].unpack('V2Q<6')
 raise 'interpreter/dynamic dependency' if [2,3].include?(type)
 if type==1
  raise 'unsafe load' unless off+files<=data.bytesize && files<=mem && flags&3!=3 && align>0 && off%align==va%align
  loads << [va,va+files,flags]
 end
 stack=true if type==0x6474e551 && flags==6
end
raise 'entry not executable or executable stack' unless stack && loads.any?{|lo,hi,flags|entry>=lo && entry<hi && flags&1==1}
RUBY
		cp "$image" "$work/expected"
		run "$compiler" build "$work/cases/$name.meh" --stdlib "$stdlib" --target linux/amd64 --strip never -o "$image"
		cmp "$work/expected" "$image"
		actual=0
		if [ -n "${AMD64_EXECUTABLE_RUNNER:-}" ]; then "$AMD64_EXECUTABLE_RUNNER" "$image" || actual=$?
		elif [ "$(uname -s):$(uname -m)" = Linux:x86_64 ]; then "$image" || actual=$?
		else printf 'Linux amd64 execution host or AMD64_EXECUTABLE_RUNNER required\n' >&2; exit 1
		fi
		test "$actual" = "$expected" || { printf '%s: expected exit %s, got %s\n' "$spec" "$expected" "$actual" >&2; exit 1; }
	done
done
reject() {
	expected=$1; shift
	printf 'preserve output\n' > "$work/rejected"
	cp "$work/rejected" "$work/expected"
	if "$compiler" build "$work/reject.meh" --stdlib "$stdlib" --target linux/amd64 -o "$work/rejected" "$@" > "$work/reject.log" 2>&1; then cat "$work/reject.log" >&2; exit 1; fi
	grep -Fq "$expected" "$work/reject.log" || { cat "$work/reject.log" >&2; exit 1; }
	cmp "$work/expected" "$work/rejected"
}
printf 'fn main() { println(1) }\n' > "$work/reject.meh"
reject 'amd64-native:'
printf '@link linux m\nfn main() {}\n' > "$work/reject.meh"
reject 'executable foreign/link directives are not yet supported'
printf '@inc strings\nfn main() {}\n' > "$work/reject.meh"
reject 'executable imports require native module initialisation'
printf 'mut counter:int64 = 1 / 0\nfn main() int64 { ret counter }\n' > "$work/reject.meh"
reject 'module global requires a constant scalar initialiser'
printf 'fn recurse() int64 { ret recurse() }\nfn main() int64 { ret recurse() }\n' > "$work/reject.meh"
reject 'recursive calls require runtime stack growth'
printf 'fn main() {}\n' > "$work/reject.meh"
reject 'native hosted executables require --static-runtime --static-stdlib' --runtime=full
reject 'a shared standard library requires a shared Meh runtime' --static-runtime
for option in '--static-stdlib' '--linker=/missing' '--shared-runtime=external'; do
	reject 'executables currently require Linux scalar code' "$option"
done
(MEH_BACKEND_OBJECT_ONLY=1 reject 'object-only output requires a scalar library')
printf 'int native_asset;\n' > "$work/native.c"
reject 'executable native source assets are not yet supported'
rm "$work/native.c"
printf 'fn Exported() int64 { ret 1 }\n' > "$work/reject.meh"
reject 'requires MEH_BACKEND_OBJECT_ONLY=1'
test ! -s "$work/tools.log" || { cat "$work/tools.log" >&2; exit 1; }
printf 'Native amd64 executables: 12 executions, deterministic rebuilds, ELF permissions and rejection controls pass without external code-generation/link tools\n'

if [ "$(uname -s)" = Darwin ]; then
	cat > "$work/cases/foreign.meh" <<'MEH'
extern fn abs(value:int32) int32
extern fn fma(a:float64,b:float64,c:float64) float64
fn main() int64
{
	if abs(int32(-73)) != int32(73) { ret 1 }
	if fma(1.25, 2.0, -1.0) != 1.5 { ret 2 }
	ret 73
}
MEH
	mkdir -p "$work/modules/left/deep" "$work/modules/right"
	cat > "$work/modules/main.meh" <<'MEH'
@inc ./left
@inc ./right
mut Counter:int64 = 5
fn main() int64
{
	if left.Bump() != 17 or right.Read() != 50 { ret 1 }
	if left.Bump() != 18 or left.Counter != 18 or Counter != 5 { ret 2 }
	ret 73
}
MEH
	cat > "$work/modules/left/left.meh" <<'MEH'
@mod left
@inc ./deep
mut Counter:int64 = deep.Start
fn Bump() int64
{
	Counter += deep.Step(2)
	ret Counter
}
MEH
	cat > "$work/modules/left/deep/deep.meh" <<'MEH'
@mod deep
const Start:int64 = 16
mut base:int64 = 1
fn Step(value:int64) int64 { ret value - base }
MEH
	printf '@mod right\nmut Counter:int64 = 50\nfn Read() int64 { ret Counter }\n' > "$work/modules/right/right.meh"
	mkdir -p "$work/providers/dependency"
	cat > "$work/providers/main.meh" <<'MEH'
@inc ./dependency
fn main() int64
{
	if !dependency.Check() { ret 1 }
	ret 73
}
MEH
	cat > "$work/providers/dependency/links.meh" <<'MEH'
@mod dependency
@link darwin z framework CoreFoundation
@link linux UnavailableLibrary framework UnavailableFramework
@asm darwin/amd64 "provider.s"
@asm linux/amd64 "unused.s"
@impl c assemblyHelper "fallback.c"
@impl asm darwin/amd64 assemblyHelper "provider.s"
extern fn assemblyHelper(value:int64) int64
extern fn CFAbsoluteTimeGetCurrent() float64
extern fn compressBound(size:uint64) uint64
fn Check() bool
{
	ret assemblyHelper(68) == 73 and CFAbsoluteTimeGetCurrent() > 0.0 and compressBound(100) >= 100
}
MEH
	cat > "$work/providers/dependency/provider.s" <<'ASM'
.text
.globl _assemblyHelper
_assemblyHelper:
	leaq 5(%rdi), %rax
	retq
ASM
	printf '#error Assembly must take precedence\n' > "$work/providers/dependency/fallback.c"
	mkdir "$work/c-call"
	cat > "$work/c-call/main.meh" <<'MEH'
extern fn abi_narrow() int8
extern fn abi_unsigned() uint16
extern fn abi_bool(value:bool) bool
extern fn _abi_prefixed() int64
extern fn abi_wide(a:int64,b:int64,c:int64,d:int64,e:int64,f:int64,g:int64,
	x:float32,y:float64,z:float64,u:float64,v:float64,w:float64,r:float64,s:float64,t:float64) float32
fn Check() int64
{
	if abi_narrow() != int8(-73) or abi_unsigned() != uint16(65531) { ret 1 }
	if !abi_bool(false) or abi_bool(true) { ret 2 }
	if abi_wide(1,2,3,4,5,6,7,16777217.0,2.0,3.0,4.0,5.0,6.0,7.0,8.0,9.0) != 16777219.0 { ret 3 }
	if _abi_prefixed() != 73 { ret 4 }
	ret 0
}
MEH
	cat > "$work/c-call/control.c" <<'C'
#include <stdbool.h>
#include <stdint.h>
int8_t abi_narrow(void) { return -73; }
uint16_t abi_unsigned(void) { return 65531; }
bool abi_bool(bool value) { return !value; }
int64_t _abi_prefixed(void) { return 73; }
/* Both Meh float widths use C double at this boundary. */
double abi_wide(int64_t a, int64_t b, int64_t c, int64_t d, int64_t e, int64_t f, int64_t g,
                double x, double y, double z, double u, double v, double w, double r, double s, double t) {
    return (a == 1 && b == 2 && c == 3 && d == 4 && e == 5 && f == 6 && g == 7 &&
            x == 16777217.0 && y == 2.0 && z == 3.0 && u == 4.0 && v == 5.0 &&
            w == 6.0 && r == 7.0 && s == 8.0 && t == 9.0) ? 16777219.0 : 0.0;
}
extern int64_t check(void) __asm__("_c-call.Check");
int main(void) { return (int)check(); }
C
	for pipeline in legacy local registers; do
		export MEH_AMD64_PIPELINE="$pipeline"
		for spec in calls:73 void:0 named:255 wide:1 foreign:73; do
			name=${spec%:*}; expected=${spec#*:}; image="$work/macos-$name-$pipeline"
			run "$compiler" build "$work/cases/$name.meh" --stdlib "$stdlib" --target darwin/amd64 --strip never --force -o "$image"
			test -x "$image"
			run ruby - "$image" <<'RUBY'
magic, cpu, _, kind = File.binread(ARGV.fetch(0), 16).unpack('V4')
raise 'not a macOS amd64 executable' unless [magic, cpu, kind] == [0xfeedfacf, 0x01000007, 2]
RUBY
			actual=0
			/usr/bin/arch -x86_64 "$image" || actual=$?
			test "$actual" = "$expected" || { printf 'macOS %s: expected exit %s, got %s\n' "$spec" "$expected" "$actual" >&2; exit 1; }
		done
		run "$compiler" build "$work/modules/main.meh" --stdlib "$stdlib" --target darwin/amd64 --strip never --force -o "$work/macos-modules-$pipeline"
		actual=0
		/usr/bin/arch -x86_64 "$work/macos-modules-$pipeline" || actual=$?
		test "$actual" = 73 || { printf 'macOS scalar modules: expected exit 73, got %s\n' "$actual" >&2; exit 1; }
		run "$compiler" build "$work/providers/main.meh" --stdlib "$stdlib" --target darwin/amd64 --strip never --force -o "$work/macos-providers-$pipeline"
		actual=0
		/usr/bin/arch -x86_64 "$work/macos-providers-$pipeline" || actual=$?
		test "$actual" = 73 || { printf 'macOS foreign providers: expected exit 73, got %s\n' "$actual" >&2; exit 1; }
		run env MEH_BACKEND_OBJECT_ONLY=1 "$compiler" build "$work/c-call/main.meh" --stdlib "$stdlib" --target darwin/amd64 --strip never --force -o "$work/c-call.o"
		run /usr/bin/clang -arch x86_64 -Wall -Wextra -Werror -Wl,-dead_strip "$work/c-call/control.c" "$work/c-call.o" -o "$work/c-control"
		run /usr/bin/arch -x86_64 "$work/c-control"
	done
	printf 'preserve output\n' > "$work/rejected"
	cp "$work/rejected" "$work/expected"
	if "$compiler" build "$work/cases/void.meh" --stdlib "$stdlib" --target darwin/amd64 --linker /usr/bin/false -o "$work/rejected" > "$work/reject.log" 2>&1; then exit 1; fi
	grep -Fq 'linking native macOS amd64 executable failed' "$work/reject.log"
	cmp "$work/expected" "$work/rejected"
	run "$compiler" build "$work/cases/void.meh" --stdlib "$stdlib" --target darwin/amd64 --force -o "$work/stripped"
	run /usr/bin/arch -x86_64 "$work/stripped"
	if "$compiler" build "$work/cases/void.meh" --stdlib "$stdlib" --target darwin/amd64 --runtime full -o "$work/rejected" > "$work/reject.log" 2>&1; then exit 1; fi
	grep -Fq 'native hosted executables require --static-runtime --static-stdlib' "$work/reject.log"
	cmp "$work/expected" "$work/rejected"
	printf 'extern fn managed_argument(value:string)\nfn main() { managed_argument("value") }\n' > "$work/cases/managed.meh"
	if "$compiler" build "$work/cases/managed.meh" --stdlib "$stdlib" --target darwin/amd64 -o "$work/rejected" > "$work/reject.log" 2>&1; then exit 1; fi
	grep -Fq 'macOS native C calls require scalar arguments' "$work/reject.log"
	cmp "$work/expected" "$work/rejected"
	printf '@asm darwin/amd64 "context.s"\nextern fn meh_ctx_switch(from:uint64, to:uint64)\nfn main() { meh_ctx_switch(0, 0) }\n' > "$work/cases/context.meh"
	printf '.text\n.globl _meh_ctx_switch\n_meh_ctx_switch:\n\tretq\n' > "$work/cases/context.s"
	if "$compiler" build "$work/cases/context.meh" --stdlib "$stdlib" --target darwin/amd64 -o "$work/rejected" > "$work/reject.log" 2>&1; then exit 1; fi
	grep -Fq 'coroutine context calls require the selected runtime bridge and exact word ABI' "$work/reject.log" || { cat "$work/reject.log" >&2; exit 1; }
	cmp "$work/expected" "$work/rejected"
	printf '\nmut Text:string = "owned module state"\n' >> "$work/modules/left/left.meh"
	if "$compiler" build "$work/modules/main.meh" --stdlib "$stdlib" --target darwin/amd64 -o "$work/rejected" > "$work/reject.log" 2>&1; then exit 1; fi
	grep -Fq 'module global requires int64, uint64, bool, float32, float64 or a supported hosted managed handle' "$work/reject.log" || { cat "$work/reject.log" >&2; exit 1; }
	cmp "$work/expected" "$work/rejected"
	if "$compiler" build "$work/providers/main.meh" --stdlib "$stdlib" --target darwin/amd64 --cc /usr/bin/false -o "$work/rejected" > "$work/reject.log" 2>&1; then exit 1; fi
	grep -Fq 'provider.s' "$work/reject.log" || { cat "$work/reject.log" >&2; exit 1; }
	cmp "$work/expected" "$work/rejected"
	printf 'int sibling_source;\n' > "$work/providers/unsupported.c"
	if "$compiler" build "$work/providers/main.meh" --stdlib "$stdlib" --target darwin/amd64 -o "$work/rejected" > "$work/reject.log" 2>&1; then exit 1; fi
	grep -Fq 'require .s or .S assembly for foreign source assets' "$work/reject.log"
	cmp "$work/expected" "$work/rejected"
	test ! -s "$work/tools.log" || { cat "$work/tools.log" >&2; exit 1; }
	printf 'Native macOS amd64 executables, scalar C calls and foreign providers passed all pipelines with LLVM code generation denied\n'
fi
