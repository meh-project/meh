#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=$1
stdlib=$2
mld=$3
work=$4
clang=$5
ar=$(sh "$root/scripts/llvm-tool.sh" llvm-ar)
readobj=$(sh "$root/scripts/llvm-tool.sh" llvm-readobj)
mkdir -p "$work/direct"
cd "$work"

cat > provider.s <<'ASM'
.text
.globl named_export, ordinal_export
named_export:
	movl $60, %eax
	retq
ordinal_export:
	movl $6, %eax
	retq
.data
.globl counter
counter:
	.long 7
ASM
cat > head.s <<'ASM'
.section .idata$2,"dw"
.globl _head_vendor
_head_vendor:
	.rva lookup
	.long 0, 0
	.rva __vendor_iname
	.rva addresses
.section .idata$4,"dw"
lookup:
.section .idata$5,"dw"
addresses:
ASM
cat > tail.s <<'ASM'
.section .idata$4,"dw"
	.quad 0
.section .idata$5,"dw"
	.quad 0
.section .idata$7,"dw"
.globl __vendor_iname
__vendor_iname:
	.asciz "vendor.dll"
ASM
for part in named ordinal data; do
	case "$part" in
		named) public=named_call; exported=named_export ;;
		ordinal) public=ordinal_call; exported= ;;
		data) public=shared_counter; exported=counter ;;
	esac
	{
		if [ "$part" != data ]; then
			printf '.text\n.globl %s\n%s:\n\tjmpq *__imp_%s(%%rip)\n\tnop\n\tnop\n' "$public" "$public" "$public"
		fi
		printf '.section .idata$5,"dw"\n.globl __imp_%s, ___imp%s\n__imp_%s:\n___imp%s:\n' \
			"$public" "$public" "$public" "$public"
		if [ "$part" = ordinal ]; then thunk='.quad 0x8000000000000011'; else thunk='.rva import_name'; fi
		printf '\t%s\n' "$thunk"
		if [ "$part" != ordinal ]; then printf '\t.long 0\n'; fi
		printf '.section .idata$4,"dw"\n\t%s\n' "$thunk"
		if [ "$part" != ordinal ]; then
			printf '\t.long 0\n.section .idata$6,"dw"\nimport_name:\n\t.short 0\n\t.asciz "%s"\n' "$exported"
		fi
		printf '.section .idata$7,"dw"\n\t.rva _head_vendor\n'
	} > "$part.s"
done
cat > caller.S <<'ASM'
.text
.globl legacy_entry
legacy_entry:
	subq $40, %rsp
#ifdef COMPAT_IMPORTS
	callq *___impnamed_call(%rip)
#else
	callq named_call
#endif
	movl %eax, 32(%rsp)
	callq ordinal_call
	addl 32(%rsp), %eax
#ifdef COMPAT_IMPORTS
	leaq __imp_shared_counter(%rip), %rdx
	leaq ___impshared_counter(%rip), %r8
	cmpq %r8, %rdx
	jne bad
	movq (%rdx), %rdx
#else
	movq __imp_shared_counter(%rip), %rdx
#endif
	addl (%rdx), %eax
	movl %eax, %ecx
	callq ExitProcess
#ifdef COMPAT_IMPORTS
bad:
	movl $1, %ecx
	callq ExitProcess
#endif
ASM
for part in provider head tail named ordinal data; do
	"$clang" --target=x86_64-pc-windows-msvc -c "$part.s" -o "$part.obj"
done
"$clang" --target=x86_64-pc-windows-msvc -c caller.S -o caller.obj
"$clang" --target=x86_64-pc-windows-msvc -DCOMPAT_IMPORTS -c caller.S -o legacy.obj
# GNU dlltool marks line numbers stripped and marks the tail relocation-free.
for part in head named ordinal data; do
	printf '\004\000' | dd of="$part.obj" bs=1 seek=18 conv=notrunc 2>/dev/null
done
printf '\005\000' | dd of=tail.obj bs=1 seek=18 conv=notrunc 2>/dev/null
"$mld" --pe --dll --export named_export --export ordinal_export,@17,NONAME --export counter,DATA -o vendor.dll provider.obj
"$ar" rcs long.lib head.obj named.obj ordinal.obj data.obj tail.obj
printf 'LIBRARY KERNEL32.dll\nEXPORTS\n ExitProcess\n' > kernel.def
"$(dirname "$readobj")/llvm-dlltool" -m i386:x86-64 -d kernel.def -l kernel.lib
"$mld" --pe --entry legacy_entry -o client.exe caller.obj long.lib kernel.lib
"$mld" --pe --entry legacy_entry -o legacy.exe legacy.obj long.lib kernel.lib
"$mld" --pe --entry legacy_entry --whole-archive -o whole.exe legacy.obj long.lib kernel.lib
for image in client.exe legacy.exe; do
	"$readobj" --coff-imports "$image" > imports.txt
	grep -Fq 'Name: vendor.dll' imports.txt
	test "$(grep -Fc 'Symbol: named_export ' imports.txt)" -eq 1
	test "$(grep -Fc 'Symbol: counter ' imports.txt)" -eq 1
	grep -Eq 'Symbol: +\(17\)' imports.txt
done
cp long.lib long.a

cat > direct/main.meh <<'MEH'
fn main() int64 { ret 0 }
MEH
cat > direct/mehkfile <<'MEHK'
@inc mehk
fn targets()
{
	p = mehk.Project("win/gnu-long-imports")
	b = p.Binary("direct")
	b.Source("main.meh")
	b.LinkFlags("release", "/ENTRY:legacy_entry ../caller.obj ../long.a")
	mehk.AddProject(p)
}
MEHK
(cd direct && "$compiler" build . --stdlib "$stdlib" --target windows/amd64 --runtime none -o ../direct.exe)
(cd direct && "$compiler" build . --stdlib "$stdlib" --target windows/amd64 --runtime none -o ../direct.exe) > warm.log 2>&1
grep -Fq 'up to date (cached)' warm.log
if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
	for image in client.exe legacy.exe whole.exe direct.exe; do
		result=0
		"$WINDOWS_AMD64_RUNNER" "$PWD/$image" || result=$?
		test "$result" -eq 73
	done
fi

"$ar" rcs incomplete.lib head.obj named.obj ordinal.obj data.obj
if "$mld" --pe --entry legacy_entry -o incomplete.exe caller.obj incomplete.lib kernel.lib > incomplete.log 2>&1; then exit 1; fi
grep -Fq 'missing GNU import metadata symbol __vendor_iname' incomplete.log
test ! -e incomplete.exe
