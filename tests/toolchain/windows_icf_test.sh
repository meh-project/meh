#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=$1
stdlib=$2
mld=$3
work=$4
clang=$5
readobj=$(sh "$root/scripts/llvm-tool.sh" llvm-readobj)
dwarfdump=$(sh "$root/scripts/llvm-tool.sh" llvm-dwarfdump)

mkdir -p "$work"
cd "$work"
cat > functions.c <<'C'
#define public __declspec(dllexport) __declspec(noinline)
public int leaf_a(int n) { return n + 1; }
public int leaf_b(int n) { return n + 1; }
public int caller_a(int n) { return leaf_a(n) + 2; }
public int caller_b(int n) { return leaf_b(n) + 2; }

public int cycle_end_a(int n);
public int cycle_end_b(int n);
public int cycle_a(int n) { return n ? cycle_end_a(n - 1) + 4 : 7; }
public int cycle_b(int n) { return n ? cycle_end_b(n - 1) + 4 : 7; }
public int cycle_end_a(int n) { return n ? cycle_a(n - 1) + 5 : 8; }
public int cycle_end_b(int n) { return n ? cycle_b(n - 1) + 5 : 8; }

__declspec(selectany) __declspec(dllexport) int mutable_a = 3;
__declspec(selectany) __declspec(dllexport) int mutable_b = 3;
__declspec(selectany) __declspec(dllexport) const int constant_a = 9;
__declspec(selectany) __declspec(dllexport) const int constant_b = 9;
public int load_a(void) { return mutable_a; }
public int load_b(void) { return mutable_b; }
C
cat > unwind.s <<'ASM'
.section .text,"xr",discard,unwind_a
.globl unwind_a
.seh_proc unwind_a
unwind_a:
	subq $40, %rsp
	.seh_stackalloc 40
	.seh_endprologue
	nop
	addq $40, %rsp
	retq
.seh_endproc

.section .text,"xr",discard,unwind_b
.globl unwind_b
.seh_proc unwind_b
unwind_b:
	subq $40, %rsp
	.seh_stackalloc 40
	nop
	.seh_endprologue
	addq $40, %rsp
	retq
.seh_endproc

.section .text,"xr",discard,table_a
.globl table_a
table_a:
	subq $40, %rsp
	addq $40, %rsp
	retq
.Lend_a:

.section .text,"xr",discard,table_b
.globl table_b
table_b:
	subq $40, %rsp
	addq $40, %rsp
	retq
.Lend_b:

.section .xdata,"dr"
.p2align 2
.Lunwind:
	.byte 1,4,1,0,4,0x42,0,0
.section .pdata,"dr"
	.rva table_a,.Lend_a,.Lunwind
	.rva table_b,.Lend_b,.Lunwind
ASM
"$clang" --target=x86_64-pc-windows-msvc -O1 -gdwarf -ffunction-sections -c functions.c -o functions.obj
"$clang" --target=x86_64-pc-windows-msvc -c unwind.s -o unwind.obj
build_dll() {
	mode=$1
	shift
	"$mld" --pe --dll --export unwind_a --export unwind_b --export table_a --export table_b --profile-symbols "$@" \
		-o "$mode.dll" functions.obj unwind.obj
	"$readobj" --coff-exports --unwind "$mode.dll" > "$mode.txt"
	"$dwarfdump" --verify "$mode.dll"
}
build_dll default
build_dll keep --opt NOICF
build_dll writable --section .rdata,RW
build_dll one --opt NOREF,ICF=1
build_dll two --opt NOREF,ICF=2
build_dll explicit --opt NOREF,NOICF --opt ICF
if "$mld" --pe --dll --opt ICF=0 -o invalid.dll functions.obj > invalid.log 2>&1; then exit 1; fi
grep -Fq 'invalid OPT:ICF iteration count' invalid.log

rva() {
	awk -v symbol="$2" '$1 == "Name:" { name = $2 } $1 == "RVA:" && name == symbol { print $2 }' "$1.txt"
}
check_rva() {
	a=$(rva "$1" "$2")
	b=$(rva "$1" "$3")
	test -n "$a" && test -n "$b"
	test "$a" "$4" "$b"
}
for mode in default explicit; do
	check_rva "$mode" leaf_a leaf_b =
	check_rva "$mode" caller_a caller_b =
	check_rva "$mode" cycle_a cycle_b =
	check_rva "$mode" cycle_end_a cycle_end_b =
	check_rva "$mode" constant_a constant_b =
	check_rva "$mode" mutable_a mutable_b '!='
	check_rva "$mode" load_a load_b '!='
	check_rva "$mode" unwind_a unwind_b '!='
	check_rva "$mode" table_a table_b '!='
done
check_rva keep leaf_a leaf_b '!='
check_rva keep caller_a caller_b '!='
check_rva writable leaf_a leaf_b =
check_rva writable constant_a constant_b '!='
check_rva one leaf_a leaf_b =
check_rva one caller_a caller_b '!='
check_rva two caller_a caller_b =
test "$(grep -c 'RuntimeFunction {' default.txt)" -lt "$(grep -c 'RuntimeFunction {' keep.txt)"
"$readobj" --symbols default.dll > default-symbols.txt
grep -Fq 'Name: leaf_a' default-symbols.txt
grep -Fq 'Name: leaf_b' default-symbols.txt

mkdir client
cat > client/main.meh <<'MEH'
extern fn caller_a(n:int32) int32
extern fn caller_b(n:int32) int32
extern fn cycle_a(n:int32) int32
extern fn cycle_b(n:int32) int32
fn main() int64
{
	if caller_a(70) != 73 or caller_b(70) != 73 { ret 1 }
	if cycle_a(2) != 16 or cycle_b(2) != 16 { ret 2 }
	ret 73
}
MEH
cat > client/mehkfile <<'MEHK'
@inc mehk
fn targets()
{
	p = mehk.Project("win/icf")
	b = p.Binary("probe")
	b.Source("main.meh")
	b.LinkFlags("release", "../functions.obj /OPT:REF,ICF")
	mehk.AddProject(p)
}
MEHK
(cd client && "$compiler" build . --stdlib "$stdlib" --target windows/amd64 --runtime none -o probe.exe)
"$readobj" --coff-exports client/probe.exe > probe.txt
check_rva probe caller_a caller_b =
sed 's/ \/OPT:REF,ICF//' client/mehkfile > client/debug-mehkfile
mv client/debug-mehkfile client/mehkfile
(cd client && "$compiler" build . --stdlib "$stdlib" --target windows/amd64 --runtime none --debug-info -o debug.exe)
"$readobj" --coff-exports client/debug.exe > debug.txt
check_rva debug caller_a caller_b '!='
if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
	status=0
	"$WINDOWS_AMD64_RUNNER" "$work/client/probe.exe" || status=$?
	test "$status" -eq 73
fi
