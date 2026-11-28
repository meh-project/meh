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

mkdir -p "$work/absent" "$work/project"
cd "$work"
cat > optional.c <<'C'
int float_arguments(double a, double b, double c, double d, double e)
{ return (int)(a + b * 2 + c * 3 + d * 4 + e * 5); }
int integer_arguments(int a, int b, int c, int d, int e)
{ return a + b * 2 + c * 3 + d * 4 + e * 5; }
int ordinal_only(void) { return 73; }
int exported_data = 73;
C
cat > client.c <<'C'
__declspec(dllimport) void ExitProcess(unsigned);
__declspec(dllimport) void *GetModuleHandleA(const char *);
__declspec(dllimport) int float_arguments(double, double, double, double, double);
__declspec(dllimport) int ordinal_only(void);
int integer_arguments(int, int, int, int, int);
extern int helper_calls;
void reset_imports(void);
int check(void)
{
	if (GetModuleHandleA("optional.dll")) return 5;
	if (float_arguments(1, 2, 3, 4, 5) != 55) return 6;
	if (integer_arguments(1, 2, 3, 4, 5) != 55) return 7;
	if (ordinal_only() != 73 || helper_calls != 3) return 8;
	if (ordinal_only() != 73 || helper_calls != 3) return 9;
	reset_imports();
	if (GetModuleHandleA("optional.dll")) return 10;
	if (float_arguments(5, 4, 3, 2, 1) != 35 || helper_calls != 4) return 11;
	return 73;
}
void entry(void) { ExitProcess(check()); }
void unused(void) { ExitProcess(GetModuleHandleA("optional.dll") ? 12 : 73); }
C
cat > helper.c <<'C'
__declspec(dllimport) void ExitProcess(unsigned);
__declspec(dllimport) void *LoadLibraryA(const char *);
__declspec(dllimport) void *GetProcAddress(void *, const char *);
__declspec(dllimport) int FreeLibrary(void *);
__declspec(dllimport) void *RtlLookupFunctionEntry(unsigned long long, unsigned long long *, void *);
extern char __ImageBase;
struct delayed_import {
	unsigned attributes, name, handle, iat, lookup, bound, unload, timestamp;
};
static const struct delayed_import *last;
int helper_calls;
void *__delayLoadHelper2(const struct delayed_import *desc, void **slot)
{
	unsigned long long image;
	char *base = &__ImageBase;
	if (!RtlLookupFunctionEntry((unsigned long long)__builtin_return_address(0), &image, 0) ||
	    image != (unsigned long long)base) ExitProcess(13);
	if (desc->attributes != 1 || !desc->bound || !desc->unload || desc->timestamp) ExitProcess(14);
	void **handle = (void **)(base + desc->handle);
	if (!*handle) *handle = LoadLibraryA(base + desc->name);
	if (!*handle) ExitProcess(15);
	unsigned long long key = ((unsigned long long *)(base + desc->lookup))[slot - (void **)(base + desc->iat)];
	const char *name = (key >> 63) ? (const char *)(key & 65535) : base + key + 2;
	void *address = GetProcAddress(*handle, name);
	if (!address) ExitProcess(16);
	*slot = address;
	last = desc;
	++helper_calls;
	__asm__ volatile("pxor %%xmm0, %%xmm0\n\tpxor %%xmm1, %%xmm1\n\tpxor %%xmm2, %%xmm2\n\tpxor %%xmm3, %%xmm3"
	                 ::: "xmm0", "xmm1", "xmm2", "xmm3");
	return address;
}
void reset_imports(void)
{
	char *base = &__ImageBase;
	void **handle = (void **)(base + last->handle);
	void **iat = (void **)(base + last->iat);
	void **original = (void **)(base + last->unload);
	if (!FreeLibrary(*handle)) ExitProcess(17);
	*handle = 0;
	while (*original) *iat++ = *original++;
}
C
cat > missing.c <<'C'
__declspec(dllimport) void ExitProcess(unsigned);
__declspec(dllimport) int ordinal_only(void);
void entry(void) { ExitProcess(ordinal_only()); }
C
cat > data.c <<'C'
__declspec(dllimport) extern int exported_data;
int entry(void) { return exported_data; }
C
cat > library_client.c <<'C'
__declspec(dllimport) void ExitProcess(unsigned);
__declspec(dllimport) int check(void);
void entry(void) { ExitProcess(check()); }
C
cat > without_imports.c <<'C'
__declspec(dllimport) void ExitProcess(unsigned);
void entry(void) { ExitProcess(73); }
C
for name in optional client helper missing data library_client without_imports; do
	"$clang" --target=x86_64-pc-windows-msvc -c "$name.c" -o "$name.obj"
done
"$llvm_bin/llvm-ar" rcs helper.lib helper.obj
printf 'LIBRARY KERNEL32.dll\nEXPORTS\n ExitProcess\n GetModuleHandleA\n LoadLibraryA\n GetProcAddress\n FreeLibrary\n' > kernel.def
printf 'LIBRARY NTDLL.dll\nEXPORTS\n RtlLookupFunctionEntry\n' > ntdll.def
for name in kernel ntdll; do "$llvm_bin/llvm-dlltool" -m i386:x86-64 -d "$name.def" -l "$name.lib"; done
"$mld" --pe --dll --export float_arguments --export integer_arguments --export ordinal_only,@31,NONAME \
	--export exported_data,DATA -o optional.dll optional.obj
for entry in entry unused; do
	output=run.exe
	if [ "$entry" = unused ]; then output=absent/skip.exe; fi
	"$mld" --pe --entry "$entry" --delay-load OPTIONAL.DLL --delay UNLOAD -o "$output" \
		client.obj optional.lib helper.lib kernel.lib ntdll.lib
done
"$readobj" --coff-imports --unwind --coff-basereloc run.exe > run.txt
grep -Fq 'DelayImport {' run.txt
grep -Fq 'Name: optional.dll' run.txt
test "$(grep -Fc 'Name: optional.dll' run.txt)" = 1
grep -Fq 'Name: KERNEL32.dll' run.txt
grep -Fq 'Symbol: float_arguments' run.txt
grep -Eq 'BoundDelayImportTable: 0x[1-9A-Fa-f]' run.txt
grep -Eq 'UnloadDelayImportTable: 0x[1-9A-Fa-f]' run.txt
grep -Fq 'ALLOC_LARGE size=136' run.txt
grep -Fq 'Type: DIR64' run.txt
"$mld" --pe --entry unused --delay-load optional.dll --delay NOBIND -o absent/no-bind.exe \
	client.obj optional.lib helper.lib kernel.lib ntdll.lib
"$readobj" --coff-imports absent/no-bind.exe > no-bind.txt
grep -Fq 'BoundDelayImportTable: 0x0' no-bind.txt
grep -Fq 'UnloadDelayImportTable: 0x0' no-bind.txt
"$mld" --pe --dll --export check --delay-load optional.dll --delay UNLOAD -o delayed.dll \
	client.obj optional.lib helper.lib kernel.lib ntdll.lib
"$mld" --pe --entry entry -o call-dll.exe library_client.obj delayed.lib kernel.lib
"$readobj" --coff-imports delayed.dll | grep -Fq 'DelayImport {'
printf '#pragma comment(linker, "/export:delayed_alias=ordinal_only")\n' > reexport.c
cat > reexport-client.c <<'C'
__declspec(dllimport) void ExitProcess(unsigned);
__declspec(dllimport) void *GetModuleHandleA(const char *);
__declspec(dllimport) int delayed_alias(void);
void entry(void)
{
	if (GetModuleHandleA("optional.dll")) ExitProcess(21);
	if (delayed_alias() != 73 || !GetModuleHandleA("optional.dll")) ExitProcess(22);
	ExitProcess(73);
}
C
for name in reexport reexport-client; do
	"$clang" --target=x86_64-pc-windows-msvc -c "$name.c" -o "$name.obj"
done
"$mld" --pe --dll --delay-load optional.dll --delay UNLOAD -o reexport.dll \
	reexport.obj optional.lib helper.lib kernel.lib ntdll.lib
"$readobj" --coff-exports --coff-imports reexport.dll > reexport.txt
grep -Fq 'DelayImport {' reexport.txt
grep -Fq 'Name: delayed_alias' reexport.txt
grep -Eq 'Symbol: +\(31\)' reexport.txt
"$mld" --pe --entry entry -o reexport.exe reexport-client.obj reexport.lib kernel.lib
"$mld" --pe --entry entry --delay-load optional.dll -o absent/no-references.exe without_imports.obj kernel.lib
if "$readobj" --coff-imports absent/no-references.exe | grep -Fq 'DelayImport {'; then exit 1; fi
"$mld" --pe --entry entry --delay-load optional.dll --delay UNLOAD -o archive-helper.exe \
	missing.obj optional.lib helper.lib kernel.lib ntdll.lib
if "$mld" --pe --entry entry --delay-load optional.dll -o invalid.exe missing.obj optional.lib kernel.lib > missing.log 2>&1; then exit 1; fi
grep -Fq 'delay-loaded imports require __delayLoadHelper2' missing.log
if "$mld" --pe --entry entry --delay-load optional.dll --alternate-name __delayLoadHelper2=float_arguments \
	-o invalid.exe missing.obj optional.lib > recursive.log 2>&1; then exit 1; fi
grep -Fq 'the delay-load helper cannot itself be delay-loaded' recursive.log
if "$mld" --pe --entry entry --delay-load optional.dll -o invalid.exe data.obj optional.lib > data.log 2>&1; then exit 1; fi
grep -Fq 'cannot delay-load data import exported_data' data.log
test ! -e invalid.exe

cat > project/main.meh <<'MEH'
extern fn check() int32
fn main() int64 { ret int64(check()) }
MEH
cat > project/mehkfile <<'MEHK'
@inc mehk
fn targets()
{
	p = mehk.Project("win/delay-imports")
	b = p.Binary("client")
	b.Source("main.meh")
	b.LinkFlags("release", "../client.obj ../optional.lib ../helper.lib ../kernel.lib ../ntdll.lib /DeLaYlOaD:OPTIONAL.DLL /DELAY:UNLOAD")
	mehk.AddProject(p)
}
MEHK
cp optional.dll project/
(cd project && "$compiler" build . --stdlib "$stdlib" --target windows/amd64 --runtime none -o client.exe)
"$readobj" --coff-imports project/client.exe | grep -Fq 'DelayImport {'
if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
	for image in run.exe call-dll.exe reexport.exe archive-helper.exe absent/skip.exe absent/no-bind.exe absent/no-references.exe project/client.exe; do
		result=0
		(cd "$(dirname "$image")" && "$WINDOWS_AMD64_RUNNER" "$PWD/$(basename "$image")") || result=$?
		if [ "$result" -ne 73 ]; then
			printf 'Windows delayed import fixture %s returned %s (expected 73)\n' "$image" "$result" >&2
			exit 1
		fi
	done
fi
