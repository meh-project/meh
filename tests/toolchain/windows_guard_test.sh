#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=$1
stdlib=$2
mld=$3
work=$4
clang=${5:-$(command -v clang)}
readobj=$(sh "$root/scripts/llvm-tool.sh" llvm-readobj)
llvm_bin=$(dirname "$readobj")
target=x86_64-pc-windows-msvc

mkdir -p "$work/project"
cd "$work"
cat > guarded.c <<'C'
__declspec(dllimport) int dependency(void);
__declspec(dllexport) int direct(void) { return 73; }
__declspec(dllexport) int (*choose(void))(void) { return direct; }
__declspec(dllexport) int invoke(int (*callback)(void)) { return callback(); }
__declspec(dllexport) int check(void)
{
	return invoke(choose()) == 73 ? invoke(dependency) : 1;
}
C
cat > targets.s <<'ASM'
.text
.p2align 4
first:
	retq
.p2align 4
second:
	retq
.section .gljmp$y,"dr"
.symidx second
.symidx first
.symidx second
ASM
cat > authored.s <<'ASM'
.text
fallback_check:
	retq
fallback_dispatch:
	jmpq *%rax
.section .rdata,"dr"
.p2align 3
.globl __guard_check_icall_fptr
__guard_check_icall_fptr:
	.quad fallback_check
.globl __guard_dispatch_icall_fptr
__guard_dispatch_icall_fptr:
	.quad fallback_dispatch
.globl _load_config_used
_load_config_used:
	.long 192
	.zero 108
	.quad __guard_check_icall_fptr
	.quad __guard_dispatch_icall_fptr
	.quad __guard_fids_table
	.quad __guard_fids_count
	.long __guard_flags
	.zero 12
	.quad __guard_iat_table
	.quad __guard_iat_count
	.quad __guard_longjmp_table
	.quad __guard_longjmp_count
ASM
cat > helper.c <<'C'
__declspec(dllimport) void *LoadLibraryA(const char *);
__declspec(dllimport) void *GetProcAddress(void *, const char *);
extern char __ImageBase;
void *__delayLoadHelper2(const unsigned *descriptor, void **slot)
{
	char *image = &__ImageBase;
	void **module = (void **)(image + descriptor[2]);
	if (!*module) *module = LoadLibraryA(image + descriptor[1]);
	const unsigned long long *names = (const unsigned long long *)(image + descriptor[4]);
	*slot = GetProcAddress(*module, image + names[slot - (void **)(image + descriptor[3])] + 2);
	return *slot;
}
C
printf 'int dependency(void) { return 73; }\n' > dependency.c
cat > client.c <<'C'
__declspec(dllimport) int check(void);
__declspec(dllimport) void ExitProcess(unsigned);
void entry(void) { ExitProcess(check()); }
C
for source in dependency client helper; do "$clang" --target="$target" -c "$source.c" -o "$source.obj"; done
for source in targets authored; do "$clang" --target="$target" -c "$source.s" -o "$source.obj"; done
"$clang" --target="$target" -Xclang -cfguard -c guarded.c -o guarded.obj
"$readobj" --sections --relocations guarded.obj > coff.txt
grep -Fq 'Name: .gfids$y' coff.txt
grep -Fq 'Name: .giats$y' coff.txt
grep -Fq '__guard_dispatch_icall_fptr' coff.txt
printf 'LIBRARY KERNEL32.dll\nEXPORTS\n ExitProcess\n LoadLibraryA\n GetProcAddress\n' > kernel.def
"$llvm_bin/llvm-dlltool" -m i386:x86-64 -d kernel.def -l kernel.lib
"$mld" --pe --dll --export dependency -o dependency.dll dependency.obj
"$mld" --pe --dll --guard CF --merge .guard=.rdata -o guarded.dll guarded.obj authored.obj targets.obj dependency.lib
"$mld" --pe --dll --guard CF --delay-load DEPENDENCY.DLL -o delayed.dll guarded.obj targets.obj helper.obj dependency.lib kernel.lib
"$mld" --pe --dll --guard CF,NOLONGJMP -o no-jumps.dll guarded.obj targets.obj dependency.lib
"$mld" --pe --dll --guard NO -o inactive.dll guarded.obj authored.obj targets.obj dependency.lib
for image in guarded delayed no-jumps inactive; do
	"$readobj" --file-headers --sections --coff-load-config --coff-basereloc "$image.dll" > "$image.txt"
	if grep -Eq 'Name: \.(gfids|giats|gljmp) ' "$image.txt"; then exit 1; fi
done
config_u64() {
	pe=$(od -An -tu4 -j 60 -N 4 "$1")
	rva=$(od -An -tu4 -j "$((pe + 24 + 112 + 80))" -N 4 "$1")
	offset=$("$readobj" --sections "$1" | awk '
		/VirtualAddress:/ { address = $2 }
		/RawDataSize:/ { size = $2 }
		/PointerToRawData:/ { print address, size, $2 }
	' | while read -r address size raw; do
		if [ "$rva" -ge "$((address))" ] && [ "$rva" -lt "$((address + size))" ]; then
			printf '%s\n' "$((rva - address + raw))"
			break
		fi
	done)
	test -n "$offset"
	value=$(od -An -tu8 -j "$((offset + $2))" -N 8 "$1")
	printf '%s\n' "$((value))"
}
grep -Fq 'IMAGE_DLL_CHARACTERISTICS_GUARD_CF' guarded.txt
grep -Fq 'GuardCFFunctionCount: 4' guarded.txt
test "$(config_u64 guarded.dll 168)" -eq 1
test "$(config_u64 guarded.dll 184)" -eq 2
grep -Fq 'CF_LONGJUMP_TABLE_PRESENT' guarded.txt
grep -Fq 'GuardCFFunctionCount: 5' delayed.txt
test "$(config_u64 delayed.dll 168)" -eq 1
grep -Fq 'Type: DIR64' delayed.txt
grep -Fq 'CF_FUNCTION_TABLE_PRESENT' no-jumps.txt
test "$(config_u64 no-jumps.dll 184)" -eq 0
if grep -Fq 'CF_LONGJUMP_TABLE_PRESENT' no-jumps.txt; then exit 1; fi
grep -Fq 'GuardCFFunctionCount: 0' inactive.txt
if grep -Fq 'IMAGE_DLL_CHARACTERISTICS_GUARD_CF' inactive.txt; then exit 1; fi
awk '/^GuardFidTable \[/ { table = 1; next } /^\]/ { table = 0 }
	table { if (last && $1 <= last) exit 1; last = $1; ++count }
	END { if (count != 4) exit 1 }' guarded.txt

cat > invalid.s <<'ASM'
.section .gfids$y,"dr"
	.long 0xffffffff
ASM
"$clang" --target="$target" -c invalid.s -o invalid.obj
if "$mld" --pe --dll --guard CF -o invalid.dll guarded.obj dependency.lib invalid.obj > invalid.log 2>&1; then exit 1; fi
grep -Fq 'invalid symbol index in .gfids$y' invalid.log
if "$mld" --pe --dll --guard CF --dynamic-base no -o invalid.dll guarded.obj dependency.lib > aslr.log 2>&1; then exit 1; fi
grep -Fq 'GUARD:CF requires DYNAMICBASE' aslr.log
if "$mld" --pe --dll --guard CF --section .guard,RW -o invalid.dll guarded.obj dependency.lib > writable.log 2>&1; then exit 1; fi
grep -Fq 'CFG tables require a read-only section' writable.log
test ! -e invalid.dll

cat > project/main.meh <<'MEH'
extern fn check() int32
fn main() int64 { ret int64(check()) }
MEH
cat > project/mehkfile <<'MEHK'
@inc mehk
fn targets()
{
	p = mehk.Project("win/control-flow-guard")
	b = p.Binary("probe")
	b.Source("main.meh")
	b.LinkFlags("release", "../guarded.obj ../targets.obj ../dependency.lib /GuArD:CF")
	mehk.AddProject(p)
}
MEHK
cp dependency.dll project/
(cd project && "$compiler" build . --stdlib "$stdlib" --target windows/amd64 --runtime none -o probe.exe)
"$readobj" --file-headers project/probe.exe | grep -Fq 'IMAGE_DLL_CHARACTERISTICS_GUARD_CF'
if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
	for library in guarded delayed; do
		"$mld" --pe --entry entry -o "call-$library.exe" client.obj "$library.lib" kernel.lib
	done
	for image in call-guarded.exe call-delayed.exe project/probe.exe; do
		result=0
		(cd "$(dirname "$image")" && "$WINDOWS_AMD64_RUNNER" "$PWD/$(basename "$image")") || result=$?
		if [ "$result" -ne 73 ]; then
			printf 'Windows CFG fixture %s returned %s (expected 73)\n' "$image" "$result" >&2
			exit 1
		fi
	done
fi
