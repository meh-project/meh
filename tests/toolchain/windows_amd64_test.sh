#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: windows_amd64_test.sh COMPILER [STDLIB] [MLD]}
stdlib=${2:-$root/stdlib}
mld=${3:-}
readobj=$(sh "$root/scripts/llvm-tool.sh" llvm-readobj)
clang=$(command -v clang)
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-windows-amd64.XXXXXX")
cleanup() {
	status=$?
	if [ "$status" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then
		rm -rf "$work"
	else
		printf 'Windows AMD64 artefacts: %s\n' "$work" >&2
	fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

export MEH_CACHE_DIR="$work/cache"
mkdir -p "$work/console/offsets" "$work/mixed" "$work/sdk" "$work/provider" "$work/consumer" "$work/deny"
cat > "$work/deny/blocked" <<'SH'
#!/bin/sh
printf '%s\n' "$0" >> "$MEH_WINDOWS_TOOL_LOG"
exit 97
SH
chmod +x "$work/deny/blocked"
for tool in cc c++ clang clang++ as ld ld.lld lld-link lib llvm-lib llvm-as llc; do
	ln -s blocked "$work/deny/$tool"
done
export MEH_WINDOWS_TOOL_LOG="$work/tools.log"

build() {
	"$compiler" build "$@" --stdlib "$stdlib" --target windows/amd64 --runtime none
}
pure_build() {
	PATH="$work/deny:$PATH" build "$@"
}
run_windows() {
	if [ -z "${WINDOWS_AMD64_RUNNER:-}" ]; then return; fi
	code=0
	"$WINDOWS_AMD64_RUNNER" "$1" || code=$?
	test "$code" -eq 73
}

cat > "$work/console/main.meh" <<'MEH'
@asm windows/amd64 "data.s"
@inc ./offsets
extern fn fixture() int64
fn main() int64 { ret fixture() + offsets.Offset() + offsets.Host() }
MEH
cat > "$work/console/offsets/offset_windows_x86_64.meh" <<'MEH'
@mod offsets
fn Offset() int64 { ret 0 }
MEH
cat > "$work/console/offsets/offset_windows.meh" <<'MEH'
@mod offsets
fn Offset() int64 { ret 1 }
MEH
cat > "$work/console/offsets/offset_linux_x86_64.meh" <<'MEH'
@mod offsets
fn Offset() int64 { ret 2 }
MEH
cat > "$work/console/offsets/host_windows.meh" <<'MEH'
@mod offsets
fn Host() int64 { ret 0 }
MEH
cat > "$work/console/data.s" <<'ASM'
.text
.globl fixture
fixture:
	movq proc(%rip), %rax
	jmp *%rax
target:
	movq $73, %rax
	retq
.section .rdata,"dr"
.p2align 3
proc:
	.quad target
ASM
pure_build "$work/console/main.meh" -o "$work/console.exe"
"$readobj" --file-headers --coff-imports --coff-basereloc --unwind "$work/console.exe" > "$work/console.txt"
grep -Fq 'IMAGE_FILE_MACHINE_AMD64' "$work/console.txt"
grep -Fq 'Symbol: ExitProcess' "$work/console.txt"
grep -Fq 'DIR64' "$work/console.txt"
grep -Fq 'ALLOC_SMALL size=40' "$work/console.txt"
run_windows "$work/console.exe"

mkdir "$work/memory"
sed '1d' "$stdlib/runtime/coro_memory_windows_x86_64.meh" > "$work/memory/platform.meh"
cat > "$work/memory/main.meh" <<'MEH'
@unsafe fn checkMemory() int64
{
	page = uint(RuntimePageSize)
	base = coroMemReserveArena(page * 2)
	if base == uint(0) { ret 1 }
	if coroMemCommit(base + page, page, 3) != 0 { ret 2 }
	if rawLoad64(base + page, 0) != 0 { ret 3 }
	rawStore64(base + page, int(page) - 8, 73)
	if rawLoad64(base + page, int(page) - 8) != 73 { ret 4 }
	if coroMemRelease(base, page * 2) != 0 { ret 5 }
	if coroMemRelease(base, page * 2) == 0 { ret 6 }
	heap = coroMemMap(page, true)
	if heap == uint(0) { ret 7 }
	rawStore64(heap, 0, 73)
	if rawLoad64(heap, 0) != 73 or coroMemRelease(heap, page) != 0 { ret 8 }
	ret 73
}
fn main() int64 { ret checkMemory() }
MEH
pure_build "$work/memory" -o "$work/memory.exe"
"$readobj" --coff-imports "$work/memory.exe" > "$work/memory.txt"
grep -Fq 'Symbol: VirtualAlloc' "$work/memory.txt"
grep -Fq 'Symbol: VirtualFree' "$work/memory.txt"
run_windows "$work/memory.exe"

mkdir -p "$work/sync/asm"
cp "$stdlib/runtime/scheduler_sync_windows_x86_64.meh" "$work/sync/"
cp "$stdlib/runtime/asm/scheduler_sync_windows_x86_64.s" "$work/sync/asm/"
cat > "$work/sync/main.meh" <<'MEH'
@mod runtime
extern fn ExitProcess(code:uint32)
fn trapWrite(message:string) {}
fn runtimeAbort() { ExitProcess(134) }
mut marker:int64 = 70

@unsafe fn main() int64
{
	meh_sched_lock()
	meh_sched_signal()
	meh_sched_broadcast()
	meh_sched_unlock()
	lock = meh_windows_scheduler_sync_address()
	if lock == uint(0) or (lock & 7) != uint(0) { ret 1 }
	meh_sched_queue_init(lock)
	meh_sched_queue_lock(lock)
	marker += 3
	meh_sched_queue_unlock(lock)
	ret marker
}
MEH
sync_exe="$work/sync mémoire.exe"
pure_build "$work/sync" -o "$sync_exe"
"$readobj" --coff-imports "$sync_exe" > "$work/sync.txt"
grep -Fq 'Symbol: AcquireSRWLockExclusive' "$work/sync.txt"
grep -Fq 'Symbol: InitializeSRWLock' "$work/sync.txt"
grep -Fq 'Symbol: ReleaseSRWLockExclusive' "$work/sync.txt"
grep -Fq 'Symbol: WakeConditionVariable' "$work/sync.txt"
grep -Fq 'Symbol: WakeAllConditionVariable' "$work/sync.txt"
run_windows "$sync_exe"

cp "$work/console.exe" "$work/previous.exe"
printf '\n.rva unresolved_symbol\n' >> "$work/console/data.s"
if pure_build "$work/console/main.meh" -F -o "$work/console.exe" > "$work/failure.log" 2>&1; then
	printf 'Failed link published a new image\n' >&2
	exit 1
fi
grep -Fq 'unresolved_symbol' "$work/failure.log"
cmp "$work/previous.exe" "$work/console.exe"

cat > "$work/provider/mehkfile" <<'MEHK'
@inc mehk
fn targets()
{
	p = mehk.Project("example.test/win64")
	dll = p.SharedLibrary("weights")
	dll.Source("weights.meh")
	mehk.AddProject(p)
}
MEHK
cat > "$work/provider/weights.meh" <<'MEH'
fn Mix(a:int64,b:float64,c:int64,d:float64,e:int64,f:float64) int64
{
	ret a + int64(b)*2 + c*3 + int64(d)*4 + e*5 + int64(f)*6
}
MEH
pure_build "$work/provider" -o "$work/weights.dll"
test -s "$work/weights.lib"
"$readobj" --coff-exports --unwind "$work/weights.dll" > "$work/dll.txt"
grep -Fq 'Name: weights.Mix' "$work/dll.txt"
grep -Fq 'SAVE_XMM128' "$work/dll.txt"
"$compiler" lib abi "$work/weights.dll" > "$work/abi.json"
grep -Fq '"runtimeOwnership":"none"' "$work/abi.json"
cat > "$work/consumer/main.meh" <<'MEH'
@dynlib "../weights.dll"
extern fn Mix(a:int64,b:float64,c:int64,d:float64,e:int64,f:float64) int64
fn main() int64
{
	if Mix(1,2.0,3,4.0,5,6.0) != 91 { ret 1 }
	ret 73
}
MEH
pure_build "$work/consumer/main.meh" -o "$work/consumer.exe"
"$readobj" --coff-imports "$work/consumer.exe" > "$work/consumer.txt"
grep -Fq 'Name: weights.dll' "$work/consumer.txt"
run_windows "$work/consumer.exe"

mkdir "$work/static"
cp "$work/provider/weights.meh" "$work/static/weights.meh"
sed 's/SharedLibrary/StaticLibrary/' "$work/provider/mehkfile" > "$work/static/mehkfile"
pure_build "$work/static" -o "$work/static/weights.lib"
"$readobj" --symbols "$work/static/weights.lib" > "$work/static.txt"
grep -Fq 'Name: weights.Mix' "$work/static.txt"
test ! -s "$MEH_WINDOWS_TOOL_LOG"

cat > "$work/mixed/fixture.c" <<'C'
long long fixture(long long a, double b, long long c, double d, long long e, double f)
{
	return a + (long long)b*2 + c*3 + (long long)d*4 + e*5 + (long long)f*6;
}
C
cat > "$work/mixed/main.meh" <<'MEH'
@impl c fixture "fixture.c"
extern fn fixture(a:int64,b:float64,c:int64,d:float64,e:int64,f:float64) int64
fn main() int64
{
	if fixture(1,2.0,3,4.0,5,6.0) != 91 { ret 1 }
	ret 73
}
MEH
# A header-free C fixture only needs a directory for the explicit SDK path.
build "$work/mixed/main.meh" --cc "$clang" --sysroot "$work/sdk" -o "$work/mixed.exe"
run_windows "$work/mixed.exe"

if [ -n "$mld" ]; then
	printf 'int entry(void) { return 73; }\n' > "$work/entry.c"
	"$clang" --target=x86_64-pc-windows-msvc -c "$work/entry.c" -o "$work/entry.obj"
	"$mld" --pe --entry entry -o "$work/linked.exe" "$work/entry.obj"
	"$readobj" --file-headers "$work/linked.exe" > "$work/linked.txt"
	grep -Fq 'IMAGE_FILE_MACHINE_AMD64' "$work/linked.txt"
	"$mld" --pe --dll --export entry -o "$work/linked.dll" "$work/entry.obj"
	test -s "$work/linked.lib"
	"$readobj" --coff-exports "$work/linked.dll" > "$work/linked-dll.txt"
	grep -Fq 'Name: entry' "$work/linked-dll.txt"
	printf 'invalid object' > "$work/bad.obj"
	cp "$work/linked.exe" "$work/previous.exe"
	if "$mld" --pe --entry entry -o "$work/linked.exe" "$work/entry.obj" "$work/bad.obj"; then
		printf 'Malformed COFF unexpectedly linked\n' >&2
		exit 1
	fi
	cmp "$work/previous.exe" "$work/linked.exe"
fi
printf 'ok Windows AMD64 COFF, PE, imports, unwind and scalar calls\n'
