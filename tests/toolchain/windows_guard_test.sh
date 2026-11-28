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

cat > suppression.c <<'C'
#pragma comment(linker, "/guardsym:vendor_suppressed,S")
__declspec(dllexport) int vendor_suppressed(void) { return 73; }
__declspec(dllexport) int vendor_normal(void) { return 73; }
C
"$clang" --target="$target" -ffunction-sections -c suppression.c -o suppression.obj
"$readobj" --coff-directives suppression.obj | grep -Fiq '/guardsym:vendor_suppressed,S'
"$mld" --pe --dll --guard CF -o suppression.dll suppression.obj authored.obj targets.obj
"$readobj" --file-headers --coff-load-config --coff-exports --sections suppression.dll > suppression.txt
grep -Fq 'CF_FUNCTION_TABLE_SIZE_5BYTES' suppression.txt
grep -Fq 'GuardCFFunctionCount: 2' suppression.txt
test "$(config_u64 suppression.dll 184)" -eq 2
normal=$(awk '/Name: vendor_normal$/ {getline; print $2}' suppression.txt)
suppressed=$(awk '/Name: vendor_suppressed$/ {getline; print $2}' suppression.txt)
test -n "$normal"
test -n "$suppressed"
test "$((normal))" -ne "$((suppressed))"
guard_offset=$(awk '/Name: \.guard / {guard=1} guard && /PointerToRawData:/ {print $2; exit}' suppression.txt)
test -n "$guard_offset"
guard_rva=$(awk '/Name: \.guard / {guard=1} guard && /VirtualAddress:/ {print $2; exit}' suppression.txt)
image_base=$(awk '/^  ImageBase:/ {print $2}' suppression.txt)
jump_address=$(config_u64 suppression.dll 176)
jump_offset=$((guard_offset + jump_address - image_base - guard_rva))
first_jump=$(od -An -tu4 -j "$jump_offset" -N 4 suppression.dll)
second_jump=$(od -An -tu4 -j "$((jump_offset + 5))" -N 4 suppression.dll)
test "$((second_jump - first_jump))" -eq 16
test "$(od -An -tu1 -j "$((jump_offset + 4))" -N 1 suppression.dll)" -eq 0
test "$(od -An -tu1 -j "$((jump_offset + 9))" -N 1 suppression.dll)" -eq 0
first_fid=$(od -An -tu4 -j "$((guard_offset))" -N 4 suppression.dll)
second_fid=$(od -An -tu4 -j "$((guard_offset + 5))" -N 4 suppression.dll)
test "$first_fid" -lt "$second_fid"
for entry in 0 5; do
	rva=$(od -An -tu4 -j "$((guard_offset + entry))" -N 4 suppression.dll)
	flag=$(od -An -tu1 -j "$((guard_offset + entry + 4))" -N 1 suppression.dll)
	if [ "$rva" -eq "$((suppressed))" ]; then
		test "$flag" -eq 1
	else
		test "$rva" -eq "$((normal))"
		test "$flag" -eq 0
	fi
done
"$mld" --pe --dll --guard NO -o suppression-inactive.dll suppression.obj authored.obj
"$readobj" --coff-load-config suppression-inactive.dll | grep -Fq 'GuardCFFunctionCount: 0'
cat > suppression-assembly.s <<'ASM'
.section .text$private_vendor,"xr",discard,private_vendor
.def private_vendor
.scl 3
.type 32
.endef
private_vendor:
	retq
.section .drectve,"yn"
.ascii " /GUARDSYM:private_vendor,S"
ASM
"$clang" --target="$target" -c suppression-assembly.s -o suppression-assembly.obj
"$mld" --pe --dll --guard CF -o suppression-assembly.dll suppression-assembly.obj
"$readobj" --coff-load-config suppression-assembly.dll > suppression-assembly.txt
grep -Fq 'CF_FUNCTION_TABLE_SIZE_5BYTES' suppression-assembly.txt
grep -Fq 'GuardCFFunctionCount: 1' suppression-assembly.txt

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

mkdir -p ehcont/project
(
	cd ehcont
	cat > handler.c <<'C'
__declspec(dllimport) void RaiseException(unsigned, unsigned, unsigned, const void *);
__declspec(dllexport) int recover_eh(int trigger)
{
	__try { if (trigger) RaiseException(0xe0420014, 0, 0, 0); }
	__except (1) { return 73; }
	return 42;
}
C
	cat > ehconfig.s <<'ASM'
.section .rdata,"dr"
.p2align 3
.globl _load_config_used
_load_config_used:
	.long 280
	.zero 140
	.long __guard_flags
	.zero 116
	.quad __guard_eh_cont_table
	.quad __guard_eh_cont_count
ASM
	cat > client.c <<'C'
__declspec(dllimport) int recover_eh(int);
__declspec(dllimport) void ExitProcess(unsigned);
void entry(void) { ExitProcess(recover_eh(0) == 42 ? recover_eh(1) : 1); }
C
	printf 'int leaf(void) { return 73; }\n' > leaf.c
	printf 'LIBRARY KERNEL32.dll\nEXPORTS\n ExitProcess\n RaiseException\n' > kernel.def
	printf 'LIBRARY NTDLL.dll\nEXPORTS\n __C_specific_handler\n' > ntdll.def
	for lib in kernel ntdll; do "$llvm_bin/llvm-dlltool" -m i386:x86-64 -d "$lib.def" -l "$lib.lib"; done
	"$clang" --target="$target" -Xclang -ehcontguard -c handler.c -o handler.obj
	"$clang" --target="$target" -ffunction-sections -c handler.c -o legacy-comdat.obj
	"$clang" --target="$target" -c handler.c -o legacy.obj
	"$clang" --target="$target" -c ehconfig.s -o ehconfig.obj
	"$clang" --target="$target" -c client.c -o client.obj
	"$clang" --target="$target" -c leaf.c -o leaf.obj
	"$readobj" --sections handler.obj | grep -Fq 'Name: .gehcont$y'
	"$mld" --pe --dll --guard EHCONT --cet-compat yes --merge .dbgext=.rdata \
		-o annotated.dll handler.obj ehconfig.obj kernel.lib ntdll.lib
	"$mld" --pe --dll --guard CF,EHCONT --cet-compat no -o inferred.dll legacy-comdat.obj kernel.lib ntdll.lib > inferred.log 2>&1
	grep -Fq 'inferred EH continuations from legacy COMDAT scopes' inferred.log
	"$mld" --pe --dll --guard EHCONT --export leaf -o empty.dll leaf.obj
	"$mld" --pe --dll --guard EHCONT,EHCONT- --cet-compat yes --export leaf -o cet-only.dll leaf.obj
	for image in annotated inferred empty cet-only; do
		"$readobj" --file-headers --sections --coff-load-config --coff-debug-directory "$image.dll" > "$image.txt"
		if grep -Fq 'Name: .gehcont ' "$image.txt"; then exit 1; fi
	done
	grep -Fq 'ExtendedDLLCharacteristics (0x14)' annotated.txt
	grep -Fq 'IMAGE_DLL_CHARACTERISTICS_EX_CET_COMPAT' annotated.txt
	grep -Fq 'EH_CONTINUATION_TABLE_PRESENT' annotated.txt
	grep -Fq 'CF_LONGJUMP_TABLE_PRESENT' inferred.txt
	grep -Fq 'EH_CONTINUATION_TABLE_PRESENT' inferred.txt
	if grep -Fq 'ExtendedDLLCharacteristics' inferred.txt; then exit 1; fi
	test "$(config_u64 annotated.dll 272)" -eq 1
	test "$(config_u64 inferred.dll 272)" -eq 1
	test "$(config_u64 annotated.dll 264)" -gt 0
	grep -Fq 'EH_CONTINUATION_TABLE_PRESENT' empty.txt
	test "$(config_u64 empty.dll 264)" -eq 0
	test "$(config_u64 empty.dll 272)" -eq 0
	grep -Fq 'IMAGE_DLL_CHARACTERISTICS_EX_CET_COMPAT' cet-only.txt
	if grep -Fq 'EH_CONTINUATION_TABLE_PRESENT' cet-only.txt; then exit 1; fi
	if "$mld" --pe --dll --guard EHCONT -o invalid.dll legacy.obj kernel.lib ntdll.lib > legacy.log 2>&1; then exit 1; fi
	grep -Fq 'legacy SEH requires COMDAT unwind sections for EHCONT' legacy.log
	"$llvm_bin/llvm-objcopy" --redefine-sym __C_specific_handler=legacy_complex_handler legacy-comdat.obj complex.obj
	if "$mld" --pe --dll --guard EHCONT -o invalid.dll complex.obj kernel.lib > complex.log 2>&1; then exit 1; fi
	grep -Fq 'legacy_complex_handler requires EHCONT-instrumented COFF' complex.log
	cat > unresolved-unwind.s <<'ASM'
.text
start:
	retq
end:
.section .pdata,"dr"
	.rva start, end
	.long 32
ASM
	"$clang" --target="$target" -c unresolved-unwind.s -o unresolved-unwind.obj
	if "$mld" --pe --dll --guard EHCONT -o invalid.dll leaf.obj unresolved-unwind.obj > unwind.log 2>&1; then exit 1; fi
	grep -Fq 'missing legacy EH unwind RVA relocation' unwind.log
	cat > malformed.s <<'ASM'
.section .gehcont$y,"dr"
	.long 0xffffffff
ASM
	"$clang" --target="$target" -c malformed.s -o malformed.obj
	if "$mld" --pe --dll --guard EHCONT -o invalid.dll leaf.obj malformed.obj > malformed.log 2>&1; then exit 1; fi
	grep -Fq 'invalid symbol index in .gehcont$y' malformed.log
	cat > noncode.s <<'ASM'
.data
not_a_continuation:
	.long 1
.section .gehcont$y,"dr"
.symidx not_a_continuation
ASM
	"$clang" --target="$target" -c noncode.s -o noncode.obj
	if "$mld" --pe --dll --guard EHCONT -o invalid.dll leaf.obj noncode.obj > noncode.log 2>&1; then exit 1; fi
	grep -Fq 'invalid executable target in .gehcont$y' noncode.log
	test ! -e invalid.dll

	cat > project/main.meh <<'MEH'
extern fn recover_eh(trigger:int32) int32
fn main() int64 { ret int64(recover_eh(1)) }
MEH
	cat > project/mehkfile <<'MEHK'
@inc mehk
fn targets()
{
	p = mehk.Project("win/eh-continuations")
	b = p.Binary("probe")
	b.Source("main.meh")
	b.LinkFlags("release", "../handler.obj ../kernel.lib ../ntdll.lib /GUARD:CF /GUARD:EHCONT /CETCOMPAT")
	mehk.AddProject(p)
}
MEHK
	(cd project && "$compiler" build . --stdlib "$stdlib" --target windows/amd64 --runtime none -o probe.exe)
	"$readobj" --file-headers --coff-load-config --coff-debug-directory project/probe.exe > project.txt
	grep -Fq 'EH_CONTINUATION_TABLE_PRESENT' project.txt
	grep -Fq 'CF_LONGJUMP_TABLE_PRESENT' project.txt
	grep -Fq 'IMAGE_DLL_CHARACTERISTICS_EX_CET_COMPAT' project.txt
	if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
		for name in annotated inferred; do
			"$mld" --pe --entry entry -o "call-$name.exe" client.obj "$name.lib" kernel.lib
		done
		for image in call-annotated.exe call-inferred.exe project/probe.exe; do
			result=0
			(cd "$(dirname "$image")" && "$WINDOWS_AMD64_RUNNER" "$PWD/$(basename "$image")") || result=$?
			if [ "$result" -ne 73 ]; then
				printf 'Windows EHCONT fixture %s returned %s (expected 73)\n' "$image" "$result" >&2
				exit 1
			fi
		done
	fi
)
