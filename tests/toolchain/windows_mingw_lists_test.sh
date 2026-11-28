#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
mld=$1
work=$2
clang=$3
readobj=$(sh "$root/scripts/llvm-tool.sh" llvm-readobj)
llvm_bin=$(dirname "$readobj")

mkdir -p "$work"
cd "$work"
cat > startup.c <<'C'
void ExitProcess(unsigned);
typedef void (*callback)(void);
extern callback const __CTOR_LIST__[];
extern callback const __DTOR_LIST__[];
static int state;
void first(void)   { state = state * 10 + 1; }
void second(void)  { state = state * 10 + 2; }
void third(void)   { state = state * 10 + 3; }
void fourth(void)  { state = state * 10 + 4; }
void fifth(void)   { state = state * 10 + 5; }
void sixth(void)   { state = state * 10 + 6; }
void entry(void) {
	unsigned long long sentinel = ~(unsigned long long)0;
	if ((unsigned long long)__CTOR_LIST__[0] != sentinel ||
	    (unsigned long long)__DTOR_LIST__[0] != sentinel)
		ExitProcess(91);
#ifdef EMPTY
	if (__CTOR_LIST__[1] || __DTOR_LIST__[1])
		ExitProcess(92);
#else
	if (__CTOR_LIST__[4] || __DTOR_LIST__[4])
		ExitProcess(92);
	for (int i = 3; i > 0; --i)
		__CTOR_LIST__[i]();
	for (int i = 1; i <= 3; ++i)
		__DTOR_LIST__[i]();
	if (state != 123456)
		ExitProcess(93);
#endif
	ExitProcess(73);
}
C
cat > numbered.s <<'ASM'
.section .ctors.65434,"dw"
.quad first
.section .ctors.65333,"dr"
.quad second
.section .dtors.65434,"dw"
.quad sixth
.section .dtors.65333,"dw"
.quad fifth
ASM
cat > plain.s <<'ASM'
.section .ctors,"dw"
.quad third
.section .dtors,"dw"
.quad fourth
ASM
cat > provided.s <<'ASM'
.section .ctors,"dw"
.globl __CTOR_LIST__
__CTOR_LIST__: .quad -1, 0
.section .dtors,"dw"
.globl __DTOR_LIST__
__DTOR_LIST__: .quad -1, 0
ASM
compile() {
	"$clang" --target=x86_64-w64-windows-gnu -c "$@"
}
compile -O2 startup.c -o startup.obj
compile -O2 startup.c -DEMPTY -o empty.obj
for part in numbered plain provided; do compile "$part.s" -o "$part.obj"; done
"$llvm_bin/llvm-ar" rcs bounds.lib provided.obj
printf 'LIBRARY KERNEL32.dll\nEXPORTS\n ExitProcess\n UnusedWholeArchiveTestExport\n' > kernel.def
"$llvm_bin/llvm-dlltool" -m i386:x86-64 -d kernel.def -l kernel.lib

"$mld" --pe --entry entry -o ordered.exe startup.obj numbered.obj plain.obj kernel.lib
"$mld" --pe --entry entry -o empty.exe empty.obj kernel.lib
"$mld" --pe --entry entry -o provided.exe empty.obj bounds.lib kernel.lib
"$llvm_bin/llvm-ar" rcs callbacks.a numbered.obj plain.obj
"$mld" --pe --entry entry --whole-archive-library ./callbacks.a -o named.exe startup.obj callbacks.a kernel.lib
"$mld" --pe --entry entry --whole-archive -o all.exe startup.obj callbacks.a kernel.lib
if "$readobj" --coff-imports all.exe | grep -Fq 'UnusedWholeArchiveTestExport'; then exit 1; fi
"$readobj" --sections ordered.exe > sections.txt
grep -Fq 'Name: .ctors ' sections.txt
grep -Fq 'Name: .dtors ' sections.txt
if grep -Eq 'Name: \.[cd]tors\.' sections.txt; then exit 1; fi

printf '.section .ctors.00001,"dw"\n.byte 1\n' > malformed.s
compile malformed.s -o malformed.obj
if "$mld" --pe --entry entry -o malformed.exe empty.obj malformed.obj kernel.lib > malformed.log 2>&1; then exit 1; fi
grep -Fq 'invalid MinGW lifecycle contribution .ctors.00001' malformed.log
test ! -e malformed.exe
if "$mld" --pe --entry entry --whole-archive-library plain.obj -o not-archive.exe startup.obj kernel.lib > not-archive.log 2>&1; then exit 1; fi
grep -Fq 'whole-archive requires a COFF archive' not-archive.log

images='ordered.exe empty.exe provided.exe named.exe all.exe'
if [ "${4:-}" ]; then
	compiler=$4
	stdlib=$5
	mkdir project
	printf 'fn main() int64 { ret 0 }\n' > project/main.meh
	for mode in named all; do
		case "$mode" in
			named) archive='/WHOLEARCHIVE:../callbacks.a' ;;
			all) archive='/WHOLEARCHIVE ../callbacks.a ../kernel.lib' ;;
		esac
		cat > project/mehkfile <<MEHK
@inc mehk
fn targets()
{
	p = mehk.Project("win/whole-archive")
	app = p.Binary("app")
	app.Source("main.meh")
	app.LinkFlags("release", "/ENTRY:entry ../startup.obj $archive")
	mehk.AddProject(p)
}
MEHK
		(cd project && "$compiler" build . --stdlib "$stdlib" --target windows/amd64 --runtime none -o "../project-$mode.exe")
		(cd project && "$compiler" build . --stdlib "$stdlib" --target windows/amd64 --runtime none -o "../project-$mode.exe") > warm.log 2>&1
		grep -Fq 'up to date (cached)' warm.log
	done
	images="$images project-named.exe project-all.exe"
fi

if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
	for image in $images; do
		rc=0
		"$WINDOWS_AMD64_RUNNER" "$work/$image" || rc=$?
		test "$rc" -eq 73
	done
fi
