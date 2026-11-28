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
	mkdir -p api
	cp ../host.c ../kernel.lib .
	cat > main.meh <<'MEH'
@link windows kernel
@impl c entry "host.c"
extern fn entry()
fn main() { entry() }
MEH
	sed 's/^NAME host$/NAME compiled/' ../host.def > compiled.def
	cat > mehkfile <<'MEHK'
@inc mehk
fn targets()
{
	p = mehk.Project("win/exe-exports")
	binary = p.Binary("compiled")
	binary.Source("main.meh")
	binary.LinkFlags("release", "compiled.def /EXPORT:flag_alias=host_value \"/IMPLIB:api/host plugin.lib\"")
	mehk.AddProject(p)
}
MEHK
	build_host() {
		"$compiler" build . --stdlib "$stdlib" --target windows/amd64 --runtime none \
			--cc "$clang" --sysroot "$work/sdk" -o "${1:-compiled.exe}"
	}
	library="api/host plugin.lib"
	build_host > cold.log 2>&1 || { cat cold.log; exit 1; }
	if grep -Fq 'error:' cold.log; then cat cold.log; exit 1; fi
	"$readobj" --file-headers --coff-exports compiled.exe > compiled.txt
	for symbol in host_value host_data flag_alias; do grep -Fq "Name: $symbol" compiled.txt; done
	if grep -Fq 'IMAGE_FILE_DLL' compiled.txt; then exit 1; fi
	mv compiled.exe saved.exe
	mv "$library" saved.lib
	build_host > warm.log 2>&1
	grep -Fq 'up to date (cached)' warm.log
	if grep -Fq 'error:' warm.log; then cat warm.log; exit 1; fi
	cmp saved.exe compiled.exe
	cmp saved.lib "$library"

	"$mld" --pe --dll -o plugin.dll ../plugin.obj "$library"
	"$readobj" --coff-imports plugin.dll | grep -Fq 'Name: compiled.exe'
	if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
		result=0
		"$WINDOWS_AMD64_RUNNER" "$PWD/compiled.exe" || result=$?
		test "$result" -eq 73
	fi

	printf 'unrelated output\n' > unrelated
	cp unrelated "$library"
	if build_host > occupied.log 2>&1; then exit 1; fi
	grep -Fq "host plugin.lib' already exists" occupied.log
	cmp unrelated "$library"
	cmp saved.exe compiled.exe

	mkdir "$library.build.pending"
	if build_host > locked.log 2>&1; then exit 1; fi
	grep -Fq 'host plugin.lib.build.pending' locked.log
	rmdir "$library.build.pending"
	cmp unrelated "$library"
	cmp saved.exe compiled.exe

	sed 's@api/host plugin.lib@compiled.exe@' mehkfile > collision
	mv collision mehkfile
	if build_host > collision.log 2>&1; then exit 1; fi
	grep -Fq '/IMPLIB conflicts with another build output' collision.log
	cmp saved.exe compiled.exe

	sed 's@/IMPLIB:compiled.exe@/IMPLIB:api/host plugin.lib@' mehkfile > plan
	mv plan mehkfile
	cp saved.lib "$library"
	ln -s "$PWD" "$work/project-alias"
	printf '\n__declspec(dllexport) int extra_hook(void) { return 1; }\n' >> host.c
	build_host "$work/project-alias/compiled.exe" > alias.log 2>&1 || { cat alias.log; exit 1; }
	"$readobj" --file-headers "$library" | grep -Fq 'Symbol: extra_hook'
)
