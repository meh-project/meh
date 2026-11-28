#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=$1
stdlib=$2
mld=$3
work=$4
clang=${5:-$(command -v clang)}
readobj=$(sh "$root/scripts/llvm-tool.sh" llvm-readobj)
dlltool="$(dirname "$readobj")/llvm-dlltool"

mkdir -p "$work/sdk" "$work/project"
cd "$work"
cat > kernel.def <<'DEF'
LIBRARY kernel32.dll
EXPORTS
	GetModuleHandleW
	ExitProcess
DEF
cat > user.def <<'DEF'
LIBRARY user32.dll
EXPORTS
	CreateWindowExW
	DestroyWindow
DEF
"$dlltool" -m i386:x86-64 -d kernel.def -l system.lib
"$dlltool" -m i386:x86-64 -d user.def -l project/windows_ui.lib
cp system.lib project/

cat > raw.s <<'ASM'
.text
.globl entry
.seh_proc entry
entry:
	subq $40, %rsp
	.seh_stackalloc 40
	.seh_endprologue
	movl $73, %ecx
	call ExitProcess
	ud2
.seh_endproc
ASM
"$clang" --target=x86_64-pc-windows-msvc -c raw.s -o raw.obj
"$mld" --pe --entry entry --subsystem windows,6.2 -o raw.exe raw.obj system.lib
"$readobj" --file-headers raw.exe > raw.txt
grep -Fq 'Subsystem: IMAGE_SUBSYSTEM_WINDOWS_GUI' raw.txt
grep -Fq 'MinorSubsystemVersion: 2' raw.txt
grep -Fq 'MinorOperatingSystemVersion: 2' raw.txt
cat > directive.c <<'C'
#pragma comment(linker, "/subsystem:windows,6.2")
C
"$clang" --target=x86_64-pc-windows-msvc -c directive.c -o directive.obj
"$mld" --pe --entry entry --subsystem console -o directive.exe raw.obj system.lib directive.obj
"$readobj" --file-headers directive.exe > directive.txt
grep -Fq 'Subsystem: IMAGE_SUBSYSTEM_WINDOWS_GUI' directive.txt
grep -Fq 'MinorSubsystemVersion: 2' directive.txt
grep -Fq 'MinorOperatingSystemVersion: 2' directive.txt
if "$mld" --pe --entry entry --subsystem windows,65536 -o bad.exe raw.obj system.lib > bad.log 2>&1; then exit 1; fi
grep -Fq 'invalid subsystem version' bad.log
test ! -e bad.exe

cat > project/window.c <<'C'
typedef unsigned short wide;
void *GetModuleHandleW(const wide *);
void *CreateWindowExW(unsigned, const wide *, const wide *, unsigned, int, int, int, int,
                      void *, void *, void *, void *);
int DestroyWindow(void *);

int window_probe(void)
{
	static const wide name[] = {'S', 'T', 'A', 'T', 'I', 'C', 0};
	void *window = CreateWindowExW(0, name, name, 0, 0, 0, 64, 64, 0, 0, GetModuleHandleW(0), 0);
	if (!window) return 2;
	return DestroyWindow(window) ? 73 : 3;
}
C
cat > project/main.meh <<'MEH'
@link windows system windows_ui
@impl c window_probe "window.c"
extern fn window_probe() int32
fn main() int64
{
	if len(argv) != 1 or argv[0] != "gui-check" { ret 1 }
	ret int64(window_probe())
}
MEH
cat > project/mehkfile <<'MEHK'
@inc mehk
fn targets()
{
	p = mehk.Project("win/gui")
	app = p.Binary("window")
	app.Source("main.meh")
	app.LinkFlags("release", "/sUbSyStEm:WINDOWS,6.2")
	mehk.AddProject(p)
}
MEHK
build_project() (
	cd project
	"$compiler" build . --stdlib "$stdlib" --target windows/amd64 --runtime full \
		--static-runtime --static-stdlib --cc "$clang" --sysroot "$work/sdk" -o "$work/window.exe"
)
build_project
"$readobj" --file-headers window.exe > window.txt
grep -Fq 'Subsystem: IMAGE_SUBSYSTEM_WINDOWS_GUI' window.txt
grep -Fq 'MinorSubsystemVersion: 2' window.txt
mv window.exe original.exe
build_project > warm.log 2>&1
grep -Fq 'up to date (cached)' warm.log
cmp window.exe original.exe
if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
	for image in raw directive window; do
		result=0
		"$WINDOWS_AMD64_RUNNER" "$work/$image.exe" gui-check || result=$?
		if [ "$result" -ne 73 ]; then
			printf 'Windows GUI fixture %s returned %s (expected 73)\n' "$image" "$result" >&2
			exit 1
		fi
	done
fi
sed 's/WINDOWS,6\.2/CONSOLE/' project/mehkfile > project/revised
mv project/revised project/mehkfile
build_project > changed.log 2>&1
if grep -Fq 'up to date (cached)' changed.log; then exit 1; fi
"$readobj" --file-headers window.exe > changed.txt
grep -Fq 'Subsystem: IMAGE_SUBSYSTEM_WINDOWS_CUI' changed.txt
