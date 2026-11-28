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
	retq
failed:
	xorl %eax, %eax
	retq
.data
target:
	.long 73
.p2align 3
wide_address:
	.quad target
narrow_address:
	.long target
ASM
"$clang" --target=x86_64-pc-windows-msvc -c addresses.s -o addresses.obj
for dll in first second; do
	cat > "$dll.def" <<DEF
LIBRARY $dll BASE = 0x10000000
VERSION 5.7
STACKSIZE 0x200000 , 0x2000
HEAPSIZE 0x300000,0x3000
EXPORTS
	${dll}_value = check_layout
DEF
	"$mld" --pe --dll --def "$dll.def" -o "$dll.dll" addresses.obj
done
"$readobj" --file-headers --coff-basereloc first.dll > dll.txt
for field in 'ImageBase: 0x10000000' 'MajorImageVersion: 5' 'MinorImageVersion: 7' \
	'SizeOfStackReserve: 2097152' 'SizeOfStackCommit: 8192' \
	'SizeOfHeapReserve: 3145728' 'SizeOfHeapCommit: 12288' 'Type: HIGHLOW' 'Type: DIR64'
do
	grep -Fq "$field" dll.txt
done

mkdir probe
cp first.lib second.lib probe/
cat > probe/executable.def <<'DEF'
NAME probe BASE=0x140050000
VERSION 6
STACKSIZE 0x400000
HEAPSIZE 0x500000,0x5000
DEF
cat > probe/main.meh <<'MEH'
@link windows first second
extern fn first_value() int32
extern fn second_value() int32
fn main() int64
{
	if first_value() != 73 { ret 1 }
	ret int64(second_value())
}
MEH
cat > probe/mehkfile <<'MEHK'
@inc mehk
fn targets()
{
	p = mehk.Project("win/image-options")
	probe = p.Binary("probe")
	probe.Source("main.meh")
	probe.LinkFlags("release", "executable.def")
	mehk.AddProject(p)
}
MEHK
(
	cd probe
	"$compiler" build . --stdlib "$stdlib" --target windows/amd64 --runtime none -o "$work/probe.exe"
)
"$readobj" --file-headers probe.exe > exe.txt
for field in 'ImageBase: 0x140050000' 'MajorImageVersion: 6' 'MinorImageVersion: 0' \
	'SizeOfStackReserve: 4194304' 'SizeOfStackCommit: 4096' \
	'SizeOfHeapReserve: 5242880' 'SizeOfHeapCommit: 20480'
do
	grep -Fq "$field" exe.txt
done
if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
	result=0
	"$WINDOWS_AMD64_RUNNER" "$work/probe.exe" || result=$?
	if [ "$result" -ne 73 ]; then
		printf 'PE image settings fixture returned %s (expected 73)\n' "$result" >&2
		exit 1
	fi
fi

printf 'LIBRARY invalid BASE=0x10000001\n' > invalid.def
if "$mld" --pe --dll --def invalid.def -o invalid.dll addresses.obj > invalid.log 2>&1; then exit 1; fi
grep -Fq 'invalid.def:1: image base must be a non-negative multiple of 64 KiB' invalid.log
test ! -e invalid.dll
if "$mld" --pe --dll -o overflow.dll addresses.obj > overflow.log 2>&1; then exit 1; fi
grep -Fq '32-bit VA relocation cannot represent the image address' overflow.log
test ! -e overflow.dll
