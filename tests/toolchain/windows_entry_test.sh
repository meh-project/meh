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
mkdir -p "$work/project"
cd "$work"

cat > attach.c <<'C'
extern int attached;
int module_start(void *module, unsigned reason, void *reserved)
{
	(void)reserved;
	if (reason == 1) attached = module != 0;
	return 1;
}
C
cat > value.c <<'C'
int attached;
int module_value(void) { return attached ? 73 : 1; }
C
printf '#pragma comment(linker, "/entry:module_start")\n' > directive.c
"$clang" --target=x86_64-pc-windows-msvc -c attach.c -o attach.obj
"$clang" --target=x86_64-pc-windows-msvc -c value.c -o value.obj
"$clang" --target=x86_64-pc-windows-msvc -c directive.c -o directive.obj
# Keep the entry point in its own member so only the directive can pull it in.
"$llvm_bin/llvm-ar" rcs attach.lib attach.obj
"$mld" --pe --dll --export module_value -o direct.dll directive.obj value.obj attach.lib
"$mld" --pe --dll --export module_value -o uninitialised.dll value.obj attach.lib
"$readobj" --file-headers uninitialised.dll | grep -Fxq '  AddressOfEntryPoint: 0x0'
if "$mld" --pe --dll --entry absent -o invalid.dll value.obj > invalid.log 2>&1; then exit 1; fi
grep -Fq 'entry is not executable: absent' invalid.log
test ! -e invalid.dll

cp attach.obj value.obj project/
printf 'EXPORTS\n  module_value\n' > project/project.def
printf 'fn Sample() int64 { ret 1 }\n' > project/source.meh
cat > project/mehkfile <<'MEHK'
@inc mehk
fn targets()
{
	p = mehk.Project("win/entry")
	dll = p.SharedLibrary("project")
	dll.Source("source.meh")
	dll.LinkFlags("release", "/eNtRy:module_start project.def attach.obj value.obj")
	mehk.AddProject(p)
}
MEHK
(
	cd project
	"$compiler" build . --stdlib "$stdlib" --target windows/amd64 --runtime none -o "$work/project.dll"
)

cat > kernel.def <<'DEF'
LIBRARY kernel32.dll
EXPORTS
	ExitProcess
	LoadLibraryA
	GetProcAddress
	FreeLibrary
DEF
"$llvm_bin/llvm-dlltool" -m i386:x86-64 -d kernel.def -l kernel.lib
cat > probe.c <<'C'
void ExitProcess(unsigned);
void *LoadLibraryA(const char *);
void *GetProcAddress(void *, const char *);
int FreeLibrary(void *);
static int check(const char *path, int expected)
{
	void *dll = LoadLibraryA(path);
	if (!dll) return 0;
	int (*value)(void) = (int (*)(void))GetProcAddress(dll, "module_value");
	int matched = value && value() == expected;
	return FreeLibrary(dll) && matched;
}
void entry(void)
{
	if (!check(".\\direct.dll", 73)) ExitProcess(1);
	if (!check(".\\project.dll", 73)) ExitProcess(2);
	if (!check(".\\uninitialised.dll", 1)) ExitProcess(3);
	ExitProcess(73);
}
C
printf '#pragma comment(linker, "/entry:entry")\n' > probe-directive.c
"$clang" --target=x86_64-pc-windows-msvc -c probe.c -o probe.obj
"$clang" --target=x86_64-pc-windows-msvc -c probe-directive.c -o probe-directive.obj
"$mld" --pe -o probe.exe probe-directive.obj probe.obj kernel.lib
if "$mld" --pe -o no-entry.exe probe.obj kernel.lib > no-entry.log 2>&1; then exit 1; fi
grep -Fq 'an EXE requires an entry symbol' no-entry.log
test ! -e no-entry.exe
if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
	result=0
	"$WINDOWS_AMD64_RUNNER" "$work/probe.exe" || result=$?
	if [ "$result" -ne 73 ]; then
		printf 'Windows DLL entry fixture returned %s (expected 73)\n' "$result" >&2
		exit 1
	fi
fi

sed 's,/eNtRy:module_start ,,' project/mehkfile > project/revised
mv project/revised project/mehkfile
(
	cd project
	"$compiler" build . --stdlib "$stdlib" --target windows/amd64 --runtime none -o "$work/project.dll"
)
"$readobj" --file-headers project.dll | grep -Fxq '  AddressOfEntryPoint: 0x0'
