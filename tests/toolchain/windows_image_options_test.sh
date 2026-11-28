#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=$1
stdlib=$2
mld=$3
work=$4
clang=${5:-$(command -v clang)}
readobj=$(sh "$root/scripts/llvm-tool.sh" llvm-readobj)

mkdir -p "$work"
cd "$work"
cat > addresses.s <<'ASM'
.text
.globl check_layout
check_layout:
	leaq target(%rip), %rcx
	movq wide_address(%rip), %rdx
	cmpq %rcx, %rdx
	jne failed
	cmpl narrow_address(%rip), %ecx
	jne failed
	movl (%rdx), %eax
	addl first_long_value(%rip), %eax
	addl second_long_value(%rip), %eax
	retq
failed:
	xorl %eax, %eax
	retq
.data
target:
	.long 1
.p2align 3
wide_address:
	.quad target
narrow_address:
	.long target
.section .long_payload_a,"dr"
.p2align 2
first_long_value:
	.long 35
.section .long_payload_b,"dr"
.p2align 2
second_long_value:
	.long 37
ASM
"$clang" --target=x86_64-pc-windows-msvc -c addresses.s -o addresses.obj
for dll in first second; do
	base="BASE = 0x10000000"
	if [ "$dll" = second ]; then base=""; fi
	cat > "$dll.def" <<DEF
LIBRARY $dll $base
VERSION 5.7
STACKSIZE 0x200000 , 0x2000
HEAPSIZE 0x300000,0x3000
EXPORTS
	${dll}_value = check_layout
DEF
	if [ "$dll" = first ]; then set -- --profile-symbols --base 0x20000000
	else set -- --base 0x10000000,1; fi
	"$mld" --pe --dll "$@" --def "$dll.def" -o "$dll.dll" addresses.obj > "$dll.log" 2>&1
done
grep -Fq 'exceeds the BASE size 1' second.log
"$readobj" --file-headers second.dll | grep -Fq 'ImageBase: 0x10000000'
if "$mld" --pe --dll --base 0x10000001 -o bad-base.dll addresses.obj > bad-base.log 2>&1; then exit 1; fi
grep -Fq 'image base must be a non-negative multiple of 64 KiB' bad-base.log
printf '.bss\n.zero 131072\n' > extent.s
"$clang" --target=x86_64-pc-windows-msvc -c extent.s -o extent.obj
"$mld" --pe --dll -o default-base.dll extent.obj
"$readobj" --file-headers default-base.dll | grep -Fq 'ImageBase: 0x180000000'
if "$mld" --pe --dll --base 0x7FFFFFFFFFFF0000 -o bad-base.dll extent.obj > bad-base.log 2>&1; then exit 1; fi
grep -Fq 'PE virtual address range overflows' bad-base.log
"$readobj" --symbols first.dll > first.symbols
grep -Fxq '    Name: check_layout' first.symbols
"$readobj" --file-headers second.dll > second.txt
grep -Fxq '  SymbolCount: 0' second.txt
"$readobj" --file-headers --coff-basereloc --sections first.dll > dll.txt
grep -Fq 'IMAGE_DLL_CHARACTERISTICS_DYNAMIC_BASE' dll.txt
test "$(grep -c '^    Name: \.long_pa ' dll.txt)" -eq 2
for field in 'ImageBase: 0x10000000' 'MajorImageVersion: 5' 'MinorImageVersion: 7' \
	'SizeOfStackReserve: 2097152' 'SizeOfStackCommit: 8192' \
	'SizeOfHeapReserve: 3145728' 'SizeOfHeapCommit: 12288' 'Type: HIGHLOW' 'Type: DIR64'
do
	grep -Fq "$field" dll.txt
done

mkdir probe
cp first.lib second.lib probe/
cat > probe/executable.def <<'DEF'
NAME probe
VERSION 6
STACKSIZE 0x400000
HEAPSIZE 0x500000
DEF
cat > probe/main.meh <<'MEH'
@link windows first second
extern fn first_value() int32
extern fn second_value() int32
fn profiledPrivateFunction() int64 { ret int64(second_value()) }
fn main() int64
{
	if first_value() != 73 { ret 1 }
	ret profiledPrivateFunction()
}
MEH
cat > probe/mehkfile <<'MEHK'
@inc mehk
fn targets()
{
	p = mehk.Project("win/image-options")
	probe = p.Binary("probe")
	probe.Source("main.meh")
	probe.LinkFlags("release", "executable.def /ReLeAsE /BaSe:0x140050000 /StAcK:0x200000,0x6000 /HeAp:0x300000,0x5000")
	mehk.AddProject(p)
}
MEHK
(
	cd probe
	"$compiler" build . --stdlib "$stdlib" --target windows/amd64 --runtime none --profile-symbols -o "$work/probe.exe"
)
"$readobj" --file-headers probe.exe > exe.txt
for field in 'ImageBase: 0x140050000' 'MajorImageVersion: 6' 'MinorImageVersion: 0' \
	'SizeOfStackReserve: 4194304' 'SizeOfStackCommit: 24576' \
	'SizeOfHeapReserve: 5242880' 'SizeOfHeapCommit: 20480'
do
	grep -Fq "$field" exe.txt
done
nm=$(sh "$root/scripts/llvm-tool.sh" llvm-nm)
address=$("$nm" --format=posix probe.exe | awk '$1 ~ /(^|\.)profiledPrivateFunction$/ { print $3; exit }')
test -n "$address"
relative=$(printf '%x' "$((0x$address - 0x140050000))")
printf 'MEHPROFILE 3\nsamples 1\ndropped 0\nimage 0 0x140050000 %s\nsample 0:%s\n' \
	'Z:\copied profile\Probe.exe' "$relative" > windows.profile
bash "$root/scripts/profile-report.sh" windows.profile "$work/probe.exe" > profile.txt
grep -Fq 'profiledPrivateFunction' profile.txt
grep -Fxq 'unresolved addresses: 0' profile.txt
if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
	result=0
	"$WINDOWS_AMD64_RUNNER" "$work/probe.exe" || result=$?
	if [ "$result" -ne 73 ]; then
		printf 'PE image settings fixture returned %s (expected 73)\n' "$result" >&2
		exit 1
	fi
fi

(
	cd "$work"
	mkdir -p manifest
	cd manifest
	llvm_bin=$(dirname "$readobj")
	cat > dependency.c <<'C'
#pragma comment(linker, "\"/manifestdependency:type='win32' name='Microsoft.Windows.Common-Controls' version='6.0.0.0' processorArchitecture='*' publicKeyToken='6595b64144ccf1df' language='*'\"")
#pragma comment(linker, "\"/manifestdependency:name='Microsoft.Windows.Common-Controls' type='win32' version='6.0.0.0' language='*' processorArchitecture='*' publicKeyToken='6595b64144ccf1df'\"")
C
	"$clang" --target=x86_64-pc-windows-msvc -c dependency.c -o dependency.obj
	printf '9 RCDATA { 42 }\n' > payload.rc
	"$llvm_bin/llvm-rc" /fo payload.res payload.rc
	printf 'LIBRARY manifest BASE=0x10000000\n' > manifest.def
	"$mld" --pe --dll --export check_layout --def manifest.def -o manifest.dll ../addresses.obj dependency.obj payload.res
	"$readobj" --coff-resources manifest.dll > dll.txt
	grep -Fq 'Total Number of Resources: 2' dll.txt
	grep -Fq 'Type: MANIFEST (ID 24)' dll.txt
	grep -Fq 'Name: (ID 2)' dll.txt
	grep -Fq 'Name: (ID 9)' dll.txt
	test "$(grep -acF 'Microsoft.Windows.Common-Controls' manifest.dll)" -eq 1
	identity="type='win32' name='Microsoft.Windows.Common-Controls' version='6.0.0.0' processorArchitecture='*' publicKeyToken='6595b64144ccf1df' language='*'"
	"$mld" --pe --dll --manifest EMBED,ID=7 --manifest-dependency "$identity" -o custom.dll dependency.obj payload.res
	"$readobj" --coff-resources custom.dll > custom.txt
	grep -Fq 'Type: MANIFEST (ID 24)' custom.txt
	grep -Fq 'Name: (ID 7)' custom.txt
	grep -Fq 'Name: (ID 9)' custom.txt
	test "$(grep -acF 'Microsoft.Windows.Common-Controls' custom.dll)" -eq 1
	"$mld" --pe --dll --manifest NO -o no-manifest.dll dependency.obj payload.res
	"$readobj" --coff-resources no-manifest.dll > no-manifest.txt
	grep -Fq 'Name: (ID 9)' no-manifest.txt
	if grep -Fq 'Type: MANIFEST (ID 24)' no-manifest.txt; then exit 1; fi
	if "$mld" --pe --dll --manifest EMBED,ID=65536 -o rejected.dll dependency.obj > invalid-id.log 2>&1; then exit 1; fi
	grep -Fq 'MANIFEST resource ID must be between 1 and 65535' invalid-id.log

	mkdir project
	printf 'fn main() int64 { ret 73 }\n' > project/main.meh
	cat > project/mehkfile <<'MEHK'
@inc mehk
fn targets()
{
	p = mehk.Project("win/generated-manifest")
	app = p.Binary("probe")
	app.Source("main.meh")
	app.LinkFlags("release", "/MANIFEST:EMBED ../payload.res")
	mehk.AddProject(p)
}
MEHK
	(cd project && "$compiler" build . --stdlib "$stdlib" --target windows/amd64 --runtime none -o ../project.exe)
	"$readobj" --coff-resources project.exe > project.txt
	grep -Fq 'Type: MANIFEST (ID 24)' project.txt
	grep -Fq 'Name: (ID 1)' project.txt
	grep -aqF 'level="asInvoker" uiAccess="false"' project.exe

	printf 'LIBRARY KERNEL32.dll\nEXPORTS\n ExitProcess\n FindResourceA\n GetModuleHandleA\n' > kernel.def
	"$llvm_bin/llvm-dlltool" -m i386:x86-64 -d kernel.def -l kernel.lib
	cat > entry.c <<'C'
__declspec(dllimport) void ExitProcess(unsigned);
__declspec(dllimport) void *FindResourceA(void *, const char *, const char *);
__declspec(dllimport) void *GetModuleHandleA(const char *);
__declspec(dllimport) int check_layout(void);
void entry(void)
{
	void *dll = GetModuleHandleA("manifest.dll");
	ExitProcess(dll && FindResourceA(dll, (const char *)2, (const char *)24) &&
		FindResourceA(0, (const char *)1, (const char *)24) ? check_layout() : 1);
}
C
	"$clang" --target=x86_64-pc-windows-msvc -c entry.c -o entry.obj
	"$mld" --pe --entry entry -o manifest.exe entry.obj dependency.obj kernel.lib manifest.lib
	"$readobj" --coff-resources manifest.exe > exe.txt
	grep -Fq 'Type: MANIFEST (ID 24)' exe.txt
	grep -Fq 'Name: (ID 1)' exe.txt
	if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
		for image in manifest.exe project.exe; do
			result=0
			"$WINDOWS_AMD64_RUNNER" "$PWD/$image" || result=$?
			test "$result" -eq 73
		done
	fi

	printf '2 24 { 42 }\n' > conflict.rc
	"$llvm_bin/llvm-rc" /fo conflict.res conflict.rc
	"$mld" --pe --dll --manifest EMBED -o existing.dll conflict.res
	"$readobj" --coff-resources existing.dll > existing.txt
	grep -Fq 'DataSize: 2' existing.txt
	if "$mld" --pe --dll -o rejected.dll dependency.obj conflict.res > conflict.log 2>&1; then exit 1; fi
	grep -Fq 'MANIFESTDEPENDENCY conflicts with an explicit application manifest' conflict.log
	cat > invalid.c <<'C'
#pragma comment(linker, "\"/manifestdependency:type='win32' name='<invalid>' version='6.0.0.0'\"")
C
	"$clang" --target=x86_64-pc-windows-msvc -c invalid.c -o invalid.obj
	if "$mld" --pe --dll -o rejected.dll invalid.obj > invalid.log 2>&1; then exit 1; fi
	grep -Fq 'invalid MANIFESTDEPENDENCY assembly identity' invalid.log
	test ! -e rejected.dll
)

mkdir "$work/aligncomm"
(
	cd "$work/aligncomm"
	cat > common.c <<'C'
_Alignas(8192) long long aligned_common;
long long leading_common[8];
int check_alignment(void)
{
	leading_common[0] = 73;
	if (((unsigned long long)&aligned_common & 8191) != 0 || aligned_common != 0)
		return 1;
	aligned_common = 19;
	return leading_common[0];
}
C
	"$clang" --target=x86_64-w64-windows-gnu -fcommon -c common.c -o common.obj
	"$readobj" --coff-directives common.obj | grep -Fq 'aligncomm:"aligned_common",13'
	printf '#pragma comment(linker, "/aligncomm:aligned_common,0x3")\n' > weaker.c
	"$clang" --target=x86_64-pc-windows-msvc -c weaker.c -o weaker.obj
	"$mld" --pe --dll --export check_alignment -o alignment.dll common.obj weaker.obj
	"$readobj" --sections alignment.dll > sections.txt
	awk '/Name: \.bss / { bss = 1; next } bss { correct = ($2 == "0x2008"); bss = 0 } END { exit !correct }' sections.txt
	mkdir client
	cp alignment.lib client/
	cat > client/main.meh <<'MEH'
@link windows alignment
extern fn check_alignment() int32
fn main() int64 { ret int64(check_alignment()) }
MEH
	(cd client && "$compiler" build main.meh --stdlib "$stdlib" --target windows/amd64 --runtime none -o ../client.exe)
	mkdir direct
	sed '/^@link /d' client/main.meh > direct/main.meh
	cat > direct/mehkfile <<'MEHK'
@inc mehk
fn targets()
{
	p = mehk.Project("win/aligncomm")
	b = p.Binary("direct")
	b.Source("main.meh")
	b.LinkFlags("release", "../common.obj ../weaker.obj")
	mehk.AddProject(p)
}
MEHK
	(cd direct && "$compiler" build . --stdlib "$stdlib" --target windows/amd64 --runtime none -o direct.exe)
	if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
		for image in client.exe direct/direct.exe; do
			result=0
			"$WINDOWS_AMD64_RUNNER" "$PWD/$image" || result=$?
			test "$result" -eq 73
		done
	fi
	for exponent in 14 2x; do
		printf '#pragma comment(linker, "/aligncomm:aligned_common,%s")\n' "$exponent" > invalid.c
		"$clang" --target=x86_64-pc-windows-msvc -c invalid.c -o invalid.obj
		if "$mld" --pe --dll -o invalid.dll common.obj invalid.obj > invalid.log 2>&1; then exit 1; fi
		grep -Fq 'invalid ALIGNCOMM exponent' invalid.log
		test ! -e invalid.dll
	done
)

printf 'LIBRARY invalid BASE=0x10000001\n' > invalid.def
if "$mld" --pe --dll --def invalid.def -o invalid.dll addresses.obj > invalid.log 2>&1; then exit 1; fi
grep -Fq 'invalid.def:1: image base must be a non-negative multiple of 64 KiB' invalid.log
test ! -e invalid.dll
if "$mld" --pe --dll -o overflow.dll addresses.obj > overflow.log 2>&1; then exit 1; fi
grep -Fq '32-bit VA relocation cannot represent the image address' overflow.log
test ! -e overflow.dll

mkdir "$work/merge"
(
	cd "$work/merge"
	cat > merge.s <<'ASM'
.text
.globl check_merge
.seh_proc check_merge
check_merge:
	subq $40, %rsp
	.seh_stackalloc 40
	.seh_endprologue
	cmpl $0, zero_tail(%rip)
	jne failed
	movzwl first_index(%rip), %eax
	cmpw second_index(%rip), %ax
	jne failed
	leaq startup_ptr(%rip), %rcx
	leaq image_data(%rip), %rdx
	subq %rdx, %rcx
	cmpl startup_offset(%rip), %ecx
	jne failed
	movq startup_ptr(%rip), %rcx
	movl (%rcx), %eax
	addl image_data(%rip), %eax
	cmpl $73, %eax
	jne failed
	leaq check_merge(%rip), %rcx
	leaq 32(%rsp), %rdx
	xorl %r8d, %r8d
	callq RtlLookupFunctionEntry
	testq %rax, %rax
	jz failed
	movl $73, %eax
	addq $40, %rsp
	retq
failed:
	xorl %eax, %eax
	addq $40, %rsp
	retq
.seh_endproc
.section .code,"xr"
	.byte 0x90
.section .rdata,"dr"
.p2align 3
image_data:
	.quad 27
first_index:
	.secidx image_data
second_index:
	.secidx startup_ptr
startup_offset:
	.secrel32 startup_ptr
.section .CRT$XCU,"dr"
.p2align 3
startup_ptr:
	.quad startup_value
.section .rename,"dr"
startup_value:
	.long 46
.data
	.long 1
.bss
.p2align 12
zero_tail:
	.zero 8192
.section .drectve,"yn"
.ascii " /merge:.CRT=.interim /merge:.interim=.rdata /merge:.pdata=.rdata"
.ascii " /merge:.edata=.rdata /merge:.idata=.imports "
.ascii " /merge:.bss=.data "
ASM
	"$clang" --target=x86_64-pc-windows-msvc -c merge.s -o merge.obj
	printf 'LIBRARY ntdll.dll\nEXPORTS\n RtlLookupFunctionEntry\n' > unwind.def
	"$(dirname "$readobj")/llvm-dlltool" -m i386:x86-64 -d unwind.def -l unwind.lib
	"$mld" --pe --dll --export check_merge --merge .rename=.renamed --merge .text=.code -o merge.dll merge.obj unwind.lib
	"$readobj" --sections --file-headers --unwind --coff-exports --coff-basereloc merge.dll > image.txt
	grep -Fq 'Name: .renamed ' image.txt
	grep -Fq 'Name: .code ' image.txt
	awk '/Name: \.renamed / { section = 1 } section && /Characteristics/ { found = ($3 == "(0x40000040)"); section = 0 } END { exit !found }' image.txt
	awk '/Name: \.data / { data = 1 } data && /VirtualSize:/ { virtual = $2 } data && /RawDataSize:/ { raw = $2; data = 0 } END { exit !(virtual == "0x3000" && raw == 512) }' image.txt
	grep -Fq 'Name: check_merge' image.txt
	grep -Fq 'Type: DIR64' image.txt
	grep -Fq 'ExceptionTableSize: 0xC' image.txt
	if grep -Eq 'Name: \.(CRT|pdata|edata|rename|interim|bss|text) ' image.txt; then exit 1; fi
	mkdir client
	cp merge.lib client/
	cat > client/main.meh <<'MEH'
@link windows merge
extern fn check_merge() int32
fn main() int64 { ret int64(check_merge()) }
MEH
	(cd client && "$compiler" build main.meh --stdlib "$stdlib" --target windows/amd64 --runtime none -o ../client.exe)
	mkdir direct
	sed '/^@link /d' client/main.meh > direct/main.meh
	cat > direct/mehkfile <<'MEHK'
@inc mehk
fn targets()
{
	p = mehk.Project("win/merge")
	b = p.Binary("direct")
	b.Source("main.meh")
	b.LinkFlags("release", "../merge.obj ../unwind.lib /MERGE:.rename=.renamed -merge:.text=.code")
	mehk.AddProject(p)
}
MEHK
	(cd direct && "$compiler" build . --stdlib "$stdlib" --target windows/amd64 --runtime none --profile-symbols -o direct.exe)
	"$readobj" --file-headers --sections --symbols direct/direct.exe > executable.txt
	grep -Fq 'Name: check_merge' executable.txt
	grep -Fq 'Section: .code ' executable.txt
	grep -Fq 'Name: .renamed ' executable.txt
	if grep -Eq 'Name: \.(text|rename) ' executable.txt; then exit 1; fi
	grep -Eq 'ExceptionTableSize: 0x[1-9A-Fa-f]' executable.txt
	if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
		for image in client.exe direct/direct.exe; do
			result=0
			"$WINDOWS_AMD64_RUNNER" "$PWD/$image" || result=$?
			test "$result" -eq 73
		done
	fi
	if "$mld" --pe --dll --merge .rdata=.interim -o invalid.dll merge.obj unwind.lib > invalid.log 2>&1; then exit 1; fi
	grep -Fq 'cyclic MERGE directive' invalid.log
	test ! -e invalid.dll
	if "$mld" --pe --dll --merge .text= -o invalid.dll merge.obj unwind.lib > syntax.log 2>&1; then exit 1; fi
	grep -Fq 'invalid MERGE directive' syntax.log
	"$mld" --pe --dll --section .data,RWS --export check_merge -o shared.dll merge.obj unwind.lib
	"$readobj" --sections shared.dll > shared.txt
	awk '/Name: \.bss / { bss = 1 } bss && /Characteristics/ { found = ($3 == "(0xC0000080)"); bss = 0 } END { exit !found }' shared.txt
)

mkdir -p "$work/section-policy/direct" "$work/section-policy/merged" "$work/section-policy/defined" "$work/section-policy/plain"
(
	cd "$work/section-policy"
	cat > vendor.c <<'C'
#pragma section(".vendor$a", read)
#pragma section(".vendor$z", read, write)
#if defined(OVERRIDE)
#pragma comment(linker, "/SECTION:.vendor,RW")
#elif defined(MERGED)
#pragma comment(linker, "/MERGE:.vendor=.stage")
#pragma comment(linker, "/MERGE:.stage=.joined")
#pragma comment(linker, "/SECTION:.joined,R")
#endif
__declspec(dllexport) __declspec(allocate(".vendor$a")) const volatile int lower = 30;
__declspec(dllexport) __declspec(allocate(".vendor$z")) volatile int higher = 43;
__declspec(dllexport) int check_sections(void) { return lower + higher; }
C
	cat > references.s <<'ASM'
.section .rdata,"dr"
.globl section_refs
section_refs:
	.secidx lower
	.secrel32 lower
	.secidx higher
	.secrel32 higher
ASM
	"$clang" --target=x86_64-pc-windows-msvc -c vendor.c -o plain.obj
	"$clang" --target=x86_64-pc-windows-msvc -DOVERRIDE -c vendor.c -o direct.obj
	"$clang" --target=x86_64-pc-windows-msvc -DMERGED -c vendor.c -o merged.obj
	"$clang" --target=x86_64-pc-windows-msvc -c references.s -o references.obj
	"$readobj" --coff-directives direct.obj | grep -Fq '/SECTION:.vendor,RW'
	printf 'SECTIONS\n .vendor READ WRITE\n' > permissions.def
	"$mld" --pe --dll -o direct/vendor.dll direct.obj
	"$mld" --pe --dll --export section_refs,DATA -o merged/vendor.dll merged.obj references.obj
	"$mld" --pe --dll --def permissions.def -o defined/vendor.dll plain.obj
	"$mld" --pe --dll --merge .text=.code --export section_refs,DATA -o plain/vendor.dll plain.obj references.obj
	"$mld" --pe --dll --section .vendor,ALIGN=8192 -o aligned.dll plain.obj
	section_flags() {
		"$readobj" --sections "$1" | awk -v name="$2" '
			/Name:/ { section = ($2 == name) }
			section && /Characteristics/ { print $3 }'
	}
	for mode in direct defined; do
		test "$(section_flags "$mode/vendor.dll" .vendor)" = "$(printf '(0xC0000040)\n(0xC0000040)\n')"
	done
	for image in plain/vendor.dll aligned.dll; do
		test "$(section_flags "$image" .vendor)" = "$(printf '(0x40000040)\n(0xC0000040)\n')"
	done
	test "$(section_flags merged/vendor.dll .joined)" = '(0x40000040)'
	test "$(section_flags merged/vendor.dll .vendor)" = '(0xC0000040)'
	test "$(section_flags plain/vendor.dll .code)" = '(0x60000020)'

	image_location() (
		address=$("$readobj" --coff-exports "$1" | awk -v symbol="$2" '
			$1 == "Name:" && $2 == symbol { getline; print $2; exit }')
		test -n "$address"
		"$readobj" --sections "$1" | awk '
			/Number:/ { number=$2 }
			/VirtualSize:/ { size=$2 }
			/VirtualAddress:/ { rva=$2 }
			/PointerToRawData:/ { print number, size, rva, $2 }' |
		while read -r number size rva raw; do
			offset=$((address - rva))
			if [ "$offset" -ge 0 ] && [ "$offset" -lt "$((size))" ]; then
				printf '%s %s %s\n' "$number" "$offset" "$((raw + offset))"
				break
			fi
		done
	)
	for mode in plain merged; do
		image="$mode/vendor.dll"
		set -- $(image_location "$image" lower)
		lower_section=$1; lower_offset=$2
		set -- $(image_location "$image" higher)
		higher_section=$1; higher_offset=$2
		set -- $(image_location "$image" section_refs)
		refs=$3
		test "$lower_section" -ne "$higher_section"
		test "$(od -An -tu2 -j "$refs" -N 2 "$image")" -eq "$lower_section"
		test "$(od -An -tu4 -j "$((refs + 2))" -N 4 "$image")" -eq "$lower_offset"
		test "$(od -An -tu2 -j "$((refs + 6))" -N 2 "$image")" -eq "$higher_section"
		test "$(od -An -tu4 -j "$((refs + 8))" -N 4 "$image")" -eq "$higher_offset"
	done
	cat > destination.c <<'C'
#pragma section(".dest$a", read, write)
#pragma section(".dest$z", read)
__declspec(dllexport) __declspec(allocate(".dest$a")) volatile int destination_state = 11;
__declspec(dllexport) __declspec(allocate(".dest$z")) const volatile int destination_limit = 12;
C
	"$clang" --target=x86_64-pc-windows-msvc -c destination.c -o destination.obj
	"$mld" --pe --dll --merge .vendor=.dest -o destination.dll plain.obj destination.obj
	test "$(section_flags destination.dll .dest)" = "$(printf '(0xC0000040)\n(0x40000040)\n')"
	test "$(section_flags destination.dll .vendor)" = '(0xC0000040)'
	set -- $(image_location destination.dll destination_state)
	destination_section=$1
	set -- $(image_location destination.dll lower)
	test "$1" -eq "$destination_section"
	test "$2" -eq 4
	set -- $(image_location destination.dll destination_limit)
	test "$1" -ne "$destination_section"
	cat > kind.c <<'C'
#pragma section(".mixed$a", read, write)
#pragma comment(linker, "/SECTION:.mixed,ERW")
__declspec(allocate(".mixed$a")) volatile int data = 73;
#pragma code_seg(".mixed$z")
__declspec(dllexport) int check(void) { return data; }
C
	"$clang" --target=x86_64-pc-windows-msvc -c kind.c -o kind.obj
	"$mld" --pe --dll -o kind.dll kind.obj
	test "$(section_flags kind.dll .mixed)" = "$(printf '(0xE0000040)\n(0xE0000020)\n')"
	for reserved in .bss .pdata .rsrc .tls .xdata; do
		printf '.section %s$a,"dr"\n .long 1\n.section %s$z,"dw"\n .long 2\n' "$reserved" "$reserved" > reserved.s
		"$clang" --target=x86_64-pc-windows-msvc -c reserved.s -o reserved.obj
		if "$mld" --pe --dll -o invalid.dll reserved.obj > reserved.log 2>&1; then exit 1; fi
		grep -Fq "conflicting section attributes: $reserved" reserved.log
	done
	test ! -e invalid.dll
	cat > cfg.s <<'ASM'
.section .cfg$a,"xr"
.globl first_target
first_target:
	retq
.section .cfg$z,"xrw"
.globl second_target
second_target:
	retq
ASM
	"$clang" --target=x86_64-pc-windows-msvc -c cfg.s -o cfg.obj
	for mode in cfg cfg-merged; do
		set --
		if [ "$mode" = cfg-merged ]; then set -- --merge .cfg=.code; fi
		"$mld" --pe --dll --guard CF --profile-symbols --export first_target --export second_target -o "$mode.dll" cfg.obj "$@"
		"$readobj" --coff-load-config --symbols "$mode.dll" > cfg.txt
		grep -Fq 'GuardCFFunctionCount: 2' cfg.txt
		for symbol in first_target second_target; do
			set -- $(image_location "$mode.dll" "$symbol")
			section=.cfg
			if [ "$mode" = cfg-merged ] && [ "$symbol" = first_target ]; then section=.code; fi
			awk -v symbol="$symbol" -v number="$1" -v section="$section" '
				/Name:/ { matching = ($2 == symbol) }
				matching && /Section:/ && $2 == section && $3 == "(" number ")" { found = 1 }
				END { exit !found }' cfg.txt
		done
	done
	cat > direct/main.meh <<'MEH'
@link windows vendor
extern fn check_sections() int32
fn main() int64 { ret int64(check_sections()) }
MEH
	(cd direct && "$compiler" build main.meh --stdlib "$stdlib" --target windows/amd64 --runtime none -o client.exe)
	for mode in merged defined plain; do cp direct/client.exe "$mode/"; done
	if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
		for mode in direct merged defined plain; do
			result=0
			"$WINDOWS_AMD64_RUNNER" "$PWD/$mode/client.exe" || result=$?
			test "$result" -eq 73
		done
	fi
)

mkdir -p "$work/object-memory/native" "$work/object-memory/override"
(
	cd "$work/object-memory"
	cat > mailbox.s <<'ASM'
.section .mailbox,"dws"
	.p2align 2
mailbox:
	.long 23
.bss
	.p2align 2
private_word:
	.zero 4
.text
.globl check_mailbox
check_mailbox:
	movl $50, private_word(%rip)
	movl mailbox(%rip), %eax
	addl private_word(%rip), %eax
	retq
.section .drectve,"yn"
	.ascii " /merge:.mailbox=.ipc /merge:.bss=.ipc "
ASM
	"$clang" --target=x86_64-pc-windows-msvc -c mailbox.s -o mailbox.obj
	"$mld" --pe --dll --export check_mailbox -o native/mailbox.dll mailbox.obj
	"$mld" --pe --dll --section .ipc,RW --export check_mailbox -o override/mailbox.dll mailbox.obj
	"$readobj" --sections native/mailbox.dll > native/sections.txt
	"$readobj" --sections override/mailbox.dll > override/sections.txt
	awk '/Name: \.ipc / { ipc = 1 } ipc && /Characteristics/ { shared = ($3 == "(0xD0000040)"); ipc = 0 }
		/Name: \.bss / { bss = 1 } bss && /Characteristics/ { private = ($3 == "(0xC0000080)"); bss = 0 }
		END { exit !(shared && private) }' native/sections.txt
	awk '/Name: \.ipc / { ipc = 1 } ipc && /Characteristics/ { writable = ($3 == "(0xC0000040)"); ipc = 0 }
		/Name: \.bss / { bss = 1 } END { exit !(writable && !bss) }' override/sections.txt
	cat > native/main.meh <<'MEH'
@link windows mailbox
extern fn check_mailbox() int32
fn main() int64 { ret int64(check_mailbox()) }
MEH
	(cd native && "$compiler" build main.meh --stdlib "$stdlib" --target windows/amd64 --runtime none -o client.exe)
	cp native/client.exe override/
	if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
		for variant in native override; do
			result=0
			"$WINDOWS_AMD64_RUNNER" "$PWD/$variant/client.exe" || result=$?
			test "$result" -eq 73
		done
	fi
)

mkdir "$work/section-options"
(
	cd "$work/section-options"
	cat > state.s <<'ASM'
.text
.globl write_state
write_state:
	movl $73, state_value(%rip)
	movl state_value(%rip), %eax
	retq
.section .original,"dr"
.p2align 2
state_value:
	.long 0
.section .cache,"dr"
	.long 17
.section .drectve,"yn"
.ascii " /merge:.original=.state "
.ascii " /section:.state,rW,ALIGN=0x10000 /section:.cache,!k!p "
ASM
	"$clang" --target=x86_64-pc-windows-msvc -c state.s -o state.obj
	"$mld" --pe --dll --section .text,ER --export write_state -o state.dll state.obj
	"$readobj" --sections state.dll > sections.txt
	awk '/Name: \.state / { state = 1 } state && /Characteristics/ { found = ($3 == "(0xC0000040)"); state = 0 } END { exit !found }' sections.txt
	awk '/Name: \.cache / { cache = 1 } cache && /Characteristics/ { found = ($3 == "(0x4C000040)"); cache = 0 } END { exit !found }' sections.txt
	address=$(awk '/Name: \.state / { state = 1 } state && /VirtualAddress:/ { print $2; exit }' sections.txt)
	test -n "$address"
	test "$((address % 65536))" -eq 0
	mkdir client direct
	cp state.lib client/
	cat > client/main.meh <<'MEH'
@link windows state
extern fn write_state() int32
fn main() int64 { ret int64(write_state()) }
MEH
	(cd client && "$compiler" build main.meh --stdlib "$stdlib" --target windows/amd64 --runtime none -o ../client.exe)
	sed '/^@link /d' client/main.meh > direct/main.meh
	cat > direct/mehkfile <<'MEHK'
@inc mehk
fn targets()
{
	p = mehk.Project("win/section-options")
	b = p.Binary("direct")
	b.Source("main.meh")
	b.LinkFlags("release", "../state.obj /SeCtIoN:.text,ER")
	mehk.AddProject(p)
}
MEHK
	(cd direct && "$compiler" build . --stdlib "$stdlib" --target windows/amd64 --runtime none -o direct.exe)
	if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
		for image in client.exe direct/direct.exe; do
			result=0
			"$WINDOWS_AMD64_RUNNER" "$PWD/$image" || result=$?
			test "$result" -eq 73
		done
	fi
	for invalid in '.state,R,ALIGN=3' '.state,R!' '.state,UNKNOWN'; do
		if "$mld" --pe --dll --section "$invalid" -o invalid.dll state.obj > invalid.log 2>&1; then exit 1; fi
		grep -Fq 'invalid SECTION' invalid.log
		test ! -e invalid.dll
	done
	if "$mld" --pe --entry write_state --section .text,R -o invalid.exe state.obj > invalid.log 2>&1; then exit 1; fi
	grep -Fq 'entry is not executable: write_state' invalid.log
	test ! -e invalid.exe
)

mkdir "$work/definition-sections"
(
	cd "$work/definition-sections"
	sed '/^\.ascii .*\/section:/d' ../section-options/state.s > state.s
	"$clang" --target=x86_64-pc-windows-msvc -c state.s -o state.obj
	cat > state.def <<'DEF'
LIBRARY state
SECTIONS ".state" CLASS 'legacy class' READ WRITE
SEGMENTS
 .cache READ SHARED
VERSION 1.2
EXPORTS
 write_state
DEF
	"$mld" --pe --dll --section .state,R,ALIGN=0x10000 --def state.def -o state.dll state.obj
	"$readobj" --sections --coff-exports state.dll > sections.txt
	awk '/Name: \.state / { state = 1 } state && /Characteristics/ { found = ($3 == "(0xC0000040)"); state = 0 } END { exit !found }' sections.txt
	awk '/Name: \.cache / { cache = 1 } cache && /Characteristics/ { found = ($3 == "(0x50000040)"); cache = 0 } END { exit !found }' sections.txt
	grep -Fq 'Name: write_state' sections.txt
	address=$(awk '/Name: \.state / { state = 1 } state && /VirtualAddress:/ { print $2; exit }' sections.txt)
	test -n "$address"
	test "$((address % 65536))" -eq 0
	mkdir client direct
	cp state.lib ../section-options/client/main.meh client/
	(cd client && "$compiler" build main.meh --stdlib "$stdlib" --target windows/amd64 --runtime none -o ../client.exe)
	sed '/^@link /d' client/main.meh > direct/main.meh
	sed 's|../state.obj /SeCtIoN:.text,ER|../state.obj /DeF:../app.definition|' ../section-options/direct/mehkfile > direct/mehkfile
	printf 'NAME direct\nSECTIONS\n .state READ WRITE\n' > app.definition
	(cd direct && "$compiler" build . --stdlib "$stdlib" --target windows/amd64 --runtime none -o direct.exe)
	if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
		for image in client.exe direct/direct.exe; do
			result=0
			"$WINDOWS_AMD64_RUNNER" "$PWD/$image" || result=$?
			test "$result" -eq 73
		done
	fi
	printf 'LIBRARY invalid\nEXPORTS\n write_state\nSECTIONS\n .state WRITABLE\n' > invalid.def
	if "$mld" --pe --dll --def invalid.def -o invalid.dll state.obj > invalid.log 2>&1; then exit 1; fi
	grep -Fq 'invalid.def:5: invalid section attribute WRITABLE' invalid.log
	test ! -e invalid.dll
)

mkdir stack
(
	cd stack
	llvm_bin=$(dirname "$readobj")
	printf 'LIBRARY KERNEL32.dll\nEXPORTS\n ExitProcess\n GetCurrentThreadStackLimits\n' > kernel.def
	"$llvm_bin/llvm-dlltool" -m i386:x86-64 -d kernel.def -l kernel.lib
	cat > entry.c <<'C'
void ExitProcess(unsigned);
void GetCurrentThreadStackLimits(unsigned long long *, unsigned long long *);
void entry(void)
{
	unsigned long long low, high;
	GetCurrentThreadStackLimits(&low, &high);
	ExitProcess(high > low && high - low >= 0x500000 ? 73 : 1);
}
C
	printf '#pragma comment(linker, "/stack:0x300000")\n#pragma comment(linker, "/heap:0x400000")\n' > reserve.c
	printf '#pragma comment(linker, "/stack:0x500000,0x7000")\n#pragma comment(linker, "/heap:0x600000,0x8000")\n' > both.c
	for source in entry reserve both; do
		"$clang" --target=x86_64-pc-windows-msvc -c "$source.c" -o "$source.obj"
	done
	"$mld" --pe --entry entry --stack 0x200000,0x6000 --heap 0x300000,0x7000 -o reserve.exe entry.obj kernel.lib reserve.obj
	"$mld" --pe --entry entry --stack 2097152,24576 --heap 3145728,28672 -o both.exe entry.obj kernel.lib both.obj
	"$readobj" --file-headers reserve.exe > reserve.txt
	"$readobj" --file-headers both.exe > both.txt
	grep -Fxq '  SizeOfStackReserve: 3145728' reserve.txt
	grep -Fxq '  SizeOfStackCommit: 24576' reserve.txt
	grep -Fxq '  SizeOfStackReserve: 5242880' both.txt
	grep -Fxq '  SizeOfStackCommit: 28672' both.txt
	grep -Fxq '  SizeOfHeapReserve: 4194304' reserve.txt
	grep -Fxq '  SizeOfHeapCommit: 28672' reserve.txt
	grep -Fxq '  SizeOfHeapReserve: 6291456' both.txt
	grep -Fxq '  SizeOfHeapCommit: 32768' both.txt
	if "$mld" --pe --entry entry --stack '0x200000,' -o invalid.exe entry.obj kernel.lib > invalid.log 2>&1; then exit 1; fi
	grep -Fq 'invalid STACK commit size' invalid.log
	test ! -e invalid.exe
	if "$mld" --pe --entry entry --heap '0x200000,' -o invalid.exe entry.obj kernel.lib > invalid.log 2>&1; then exit 1; fi
	grep -Fq 'invalid HEAP commit size' invalid.log
	if "$mld" --pe --entry entry --heap '0x2000,0x3000' -o invalid.exe entry.obj kernel.lib > invalid.log 2>&1; then exit 1; fi
	grep -Fq 'HEAP commit size exceeds reserve size' invalid.log
	test ! -e invalid.exe
	if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
		result=0
		"$WINDOWS_AMD64_RUNNER" "$PWD/both.exe" || result=$?
		test "$result" -eq 73
		result=0
		"$WINDOWS_AMD64_RUNNER" "$PWD/reserve.exe" || result=$?
		test "$result" -eq 1
	fi
)

mkdir "$work/rebasing"
(
	cd "$work/rebasing"
	cat > address.s <<'ASM'
.text
.globl read_pointer
read_pointer:
	movq pointer(%rip), %rax
	movl (%rax), %eax
	retq
.data
value:
	.long 73
.section .rdata,"dr"
.p2align 3
pointer:
	.quad value
ASM
	"$clang" --target=x86_64-pc-windows-msvc -c address.s -o address.obj
	"$mld" --pe --dll --export read_pointer -o default.dll address.obj
	"$mld" --pe --dll --export read_pointer --base 0x26000000 --fixed yes --manifest no \
		--merge .rdata=.edata --merge .data=.edata -o fixed.dll address.obj
	"$mld" --pe --dll --export read_pointer --dynamic-base no -o preferred.dll address.obj
	"$mld" --pe --dll --export read_pointer --high-entropy-va no -o low-entropy.dll address.obj
	for image in default fixed preferred low-entropy; do
		"$readobj" --file-headers --sections --coff-basereloc "$image.dll" > "$image.txt"
	done
	grep -Fq 'IMAGE_DLL_CHARACTERISTICS_DYNAMIC_BASE' default.txt
	grep -Fq 'IMAGE_DLL_CHARACTERISTICS_HIGH_ENTROPY_VA' default.txt
	grep -Fq 'Type: DIR64' default.txt
	grep -Fq 'IMAGE_FILE_RELOCS_STRIPPED' fixed.txt
	grep -Fq 'BaseRelocationTableSize: 0x0' fixed.txt
	if grep -Eq 'DYNAMIC_BASE|Name: \.reloc |Type: DIR64' fixed.txt; then exit 1; fi
	awk '/Name: \.[^ ]+ / { section = $2 } END { exit !(section == ".edata") }' fixed.txt
	grep -Fq 'Type: DIR64' preferred.txt
	if grep -Eq 'DYNAMIC_BASE|RELOCS_STRIPPED' preferred.txt; then exit 1; fi
	grep -Fq 'IMAGE_DLL_CHARACTERISTICS_DYNAMIC_BASE' low-entropy.txt
	if grep -Fq 'HIGH_ENTROPY_VA' low-entropy.txt; then exit 1; fi
	if "$mld" --pe --dll --fixed yes --dynamic-base yes -o invalid.dll address.obj > conflict.log 2>&1; then exit 1; fi
	grep -Fq 'FIXED cannot be used with DYNAMICBASE' conflict.log
	if "$mld" --pe --dll --fixed maybe -o invalid.dll address.obj > invalid.log 2>&1; then exit 1; fi
	grep -Fq 'invalid FIXED value' invalid.log
	test ! -e invalid.dll

	mkdir direct client
	cat > direct/main.meh <<'MEH'
extern fn read_pointer() int32
fn main() int64 { ret int64(read_pointer()) }
MEH
	cat > direct/mehkfile <<'MEHK'
@inc mehk
fn targets()
{
	p = mehk.Project("win/fixed-address")
	b = p.Binary("direct")
	b.Source("main.meh")
	b.LinkFlags("release", "../address.obj /Merge:.rdata=.data /BASE:0x27000000 /FiXeD /HighEntropyVA:no")
	b.LinkFlags("movable", "../address.obj /Merge:.rdata=.data /FIXED /FIXED:NO /DYNAMICBASE:NO")
	mehk.AddProject(p)
}
MEHK
	(cd direct && "$compiler" build . --stdlib "$stdlib" --target windows/amd64 --runtime none -o direct.exe)
	(cd direct && "$compiler" build . --stdlib "$stdlib" --target windows/amd64 --runtime none --profile movable -o movable.exe)
	"$readobj" --file-headers --coff-basereloc direct/direct.exe > direct.txt
	"$readobj" --file-headers --coff-basereloc direct/movable.exe > movable.txt
	grep -Fq 'IMAGE_FILE_RELOCS_STRIPPED' direct.txt
	if grep -Eq 'DYNAMIC_BASE|HIGH_ENTROPY_VA' direct.txt; then exit 1; fi
	grep -Fq 'Type: DIR64' movable.txt
	if grep -Eq 'DYNAMIC_BASE|RELOCS_STRIPPED' movable.txt; then exit 1; fi
	cp fixed.lib fixed.dll client/
	{ printf '@link windows fixed\n'; cat direct/main.meh; } > client/main.meh
	(cd client && "$compiler" build main.meh --stdlib "$stdlib" --target windows/amd64 --runtime none -o client.exe)
	if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
		for image in direct/direct.exe direct/movable.exe client/client.exe; do
			result=0
			"$WINDOWS_AMD64_RUNNER" "$PWD/$image" || result=$?
			test "$result" -eq 73
		done
	fi
)

mkdir -p checksum/option checksum/directive
cd checksum
printf '#pragma comment(linker, "/release")\n' > directive.c
"$clang" --target=x86_64-pc-windows-msvc -c directive.c -o directive.obj
"$mld" --pe --dll --checksum --profile-symbols --export check_layout -o option/check.dll ../addresses.obj --def ../first.def
"$mld" --pe --dll --export check_layout -o directive/check.dll ../addresses.obj directive.obj --def ../first.def
checksummed() {
	pe_offset=$(od -An -tu4 -j 60 -N 4 "$1")
	test "$(od -An -tu4 -j "$((pe_offset + 88))" -N 4 "$1")" -gt 0
}
checksummed option/check.dll
checksummed directive/check.dll
checksummed ../probe.exe

if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
	llvm_bin=$(dirname "$readobj")
	printf 'LIBRARY IMAGEHLP.dll\nEXPORTS\n MapFileAndCheckSumA\n' > imagehlp.def
	printf 'LIBRARY KERNEL32.dll\nEXPORTS\n ExitProcess\n' > kernel.def
	for library in imagehlp kernel; do
		"$llvm_bin/llvm-dlltool" -m i386:x86-64 -d "$library.def" -l "$library.lib"
	done
	cat > verify.c <<'C'
unsigned MapFileAndCheckSumA(const char *, unsigned *, unsigned *);
void ExitProcess(unsigned);
static int matches(const char *path, int expected)
{
	unsigned stored, actual;
	return MapFileAndCheckSumA(path, &stored, &actual) == 0 &&
		actual != 0 && (expected ? actual == stored : stored == 0);
}
void entry(void)
{
	if (!matches(".\\option\\check.dll", 1)) ExitProcess(1);
	if (!matches(".\\directive\\check.dll", 1)) ExitProcess(2);
	if (!matches("..\\probe.exe", 1)) ExitProcess(3);
	if (!matches("..\\first.dll", 0)) ExitProcess(4);
	ExitProcess(73);
}
C
	"$clang" --target=x86_64-pc-windows-msvc -c verify.c -o verify.obj
	"$mld" --pe --entry entry -o verify.exe verify.obj imagehlp.lib kernel.lib
	result=0
	"$WINDOWS_AMD64_RUNNER" "$PWD/verify.exe" || result=$?
	if [ "$result" -ne 73 ]; then
		printf 'Windows checksum fixture returned %s (expected 73)\n' "$result" >&2
		exit 1
	fi
fi
