#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=$1
stdlib=$2
mld=$3
work=$4
clang=$5
readobj=$(sh "$root/scripts/llvm-tool.sh" llvm-readobj)
dlltool="$(dirname "$readobj")/llvm-dlltool"

mkdir -p "$work/project" "$work/sdk"
cd "$work"
cat > host.c <<'C'
__declspec(dllimport) void *LoadLibraryA(const char *);
__declspec(dllimport) void *GetProcAddress(void *, const char *);
__declspec(dllimport) void ExitProcess(unsigned);
__declspec(dllexport) int host_value(void) { return 50; }
int storage = 13;
int ordinal_impl(void) { return 10; }
void entry(void)
{
	void *plugin = LoadLibraryA("plugin.dll");
	int (*run)(void) = plugin ? (int (*)(void))GetProcAddress(plugin, "plugin_result") : 0;
	ExitProcess(run ? run() : 1);
}
C
cat > host.def <<'DEF'
NAME host
EXPORTS
	host_data = storage DATA
	host_ordinal = ordinal_impl @7 NONAME
DEF
printf 'LIBRARY KERNEL32.dll\nEXPORTS\n ExitProcess\n LoadLibraryA\n GetProcAddress\n' > kernel.def
"$dlltool" -m i386:x86-64 -d kernel.def -l kernel.lib
"$clang" --target=x86_64-pc-windows-msvc -c host.c -o host.obj
"$mld" --pe --entry entry --def host.def --implib host.lib -o host.exe host.obj kernel.lib
"$readobj" --file-headers --coff-exports host.exe > host.txt
grep -Fq 'Name: host_value' host.txt
grep -Fq 'Name: host_data' host.txt
grep -Fq 'Ordinal: 7' host.txt
if grep -Eq 'Name: host_ordinal|IMAGE_FILE_DLL' host.txt; then exit 1; fi

cat > plugin.c <<'C'
__declspec(dllimport) int host_value(void);
__declspec(dllimport) int host_ordinal(void);
__declspec(dllimport) extern int host_data;
__declspec(dllexport) int plugin_result(void)
{
	return host_value() + host_data + host_ordinal();
}
C
"$clang" --target=x86_64-pc-windows-msvc -c plugin.c -o plugin.obj
"$mld" --pe --dll -o plugin.dll plugin.obj host.lib
"$readobj" --coff-imports plugin.dll > plugin.txt
grep -Fq 'Name: host.exe' plugin.txt
grep -Fq 'Symbol: host_value ' plugin.txt
grep -Fq 'Symbol: host_data ' plugin.txt
grep -Fq 'Symbol:  (7)' plugin.txt
if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
	result=0
	"$WINDOWS_AMD64_RUNNER" "$work/host.exe" || result=$?
	test "$result" -eq 73
fi

printf 'NAME "alternate host"\n' > named.def
"$mld" --pe --entry entry --def named.def --implib named.lib -o named.exe host.obj kernel.lib
"$readobj" --file-headers named.lib > named.txt
grep -Fq 'File: alternate host.exe' named.txt
printf 'void entry(void) {}\n' > plain.c
"$clang" --target=x86_64-pc-windows-msvc -c plain.c -o plain.obj
if "$mld" --pe --entry entry --implib plain.lib -o plain.exe plain.obj > plain.log 2>&1; then exit 1; fi
grep -Fq 'an executable import library requires exports' plain.log
test ! -e plain.exe && test ! -e plain.lib

(
	cd project
	cat > main.meh <<'MEH'
@impl c probe "probe.c"
extern fn probe() int32
fn main() int64 { ret int64(probe()) }
MEH
	printf '__declspec(dllexport) int probe(void) { return 73; }\n' > probe.c
	printf 'NAME compiled\nEXPORTS\n def_alias = probe @9\n' > compiled.def
	cat > mehkfile <<'MEHK'
@inc mehk
fn targets()
{
	p = mehk.Project("win/exe-exports")
	binary = p.Binary("compiled")
	binary.Source("main.meh")
	binary.LinkFlags("release", "compiled.def /EXPORT:flag_alias=probe")
	mehk.AddProject(p)
}
MEHK
	"$compiler" build . --stdlib "$stdlib" --target windows/amd64 --runtime none \
		--cc "$clang" --sysroot "$work/sdk" -o "$work/compiled.exe"
)
"$readobj" --file-headers --coff-exports compiled.exe > compiled.txt
for symbol in probe def_alias flag_alias; do grep -Fq "Name: $symbol" compiled.txt; done
if grep -Fq 'IMAGE_FILE_DLL' compiled.txt; then exit 1; fi
if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
	result=0
	"$WINDOWS_AMD64_RUNNER" "$work/compiled.exe" || result=$?
	test "$result" -eq 73
fi
