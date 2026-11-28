#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=$1
stdlib=$2
mld=$3
work=$4
clang=$5
readobj=$(sh "$root/scripts/llvm-tool.sh" llvm-readobj)
llvm_bin=$(dirname "$readobj")

mkdir -p "$work/project"
cd "$work"
cat > caller.c <<'C'
__declspec(dllimport) int local_function(void);
__declspec(dllimport) extern int local_data;
__declspec(dllexport) int fixture(void)
{
	return local_function() + ++local_data;
}
C
cat > definition.c <<'C'
int local_function(void) { return 31; }
int local_data = 41;
C
cat > client.c <<'C'
__declspec(dllimport) int fixture(void);
__declspec(dllimport) void ExitProcess(unsigned);
void entry(void) { ExitProcess(fixture()); }
C
for source in caller definition client; do
	"$clang" --target=x86_64-pc-windows-msvc -O2 -c "$source.c" -o "$source.obj"
done
"$llvm_bin/llvm-ar" rcs definitions.lib definition.obj
printf 'LIBRARY KERNEL32.dll\nEXPORTS\n ExitProcess\n' > kernel.def
"$llvm_bin/llvm-dlltool" -m i386:x86-64 -d kernel.def -l kernel.lib

check_image() {
	"$readobj" --coff-imports --coff-basereloc "$1" > image.txt
	if grep -Fq 'Import {' image.txt; then exit 1; fi
	test "$(grep -c 'Type: DIR64' image.txt)" -eq 2
}

"$mld" --pe --dll -o fixture.dll caller.obj definition.obj
check_image fixture.dll
printf '.section .drectve,"yn"\n.ascii " /include:local_function "\n' > select.s
"$clang" --target=x86_64-pc-windows-msvc -c select.s -o select.obj
"$mld" --pe --dll -o archive.dll caller.obj select.obj definitions.lib
check_image archive.dll
if "$mld" --pe --dll -o missing.dll caller.obj definitions.lib > missing.log 2>&1; then exit 1; fi
grep -Fq 'undefined or discarded symbol __imp_local_function' missing.log
test ! -e missing.dll

cat > project/main.meh <<'MEH'
fn Keep() int64 { ret 1 }
MEH
cat > project/mehkfile <<'MEHK'
@inc mehk
fn targets()
{
	p = mehk.Project("win/local-import")
	dll = p.SharedLibrary("fixture")
	dll.Source("main.meh")
	dll.LinkFlags("release", "../caller.obj ../definition.obj")
	mehk.AddProject(p)
}
MEHK
(cd project && "$compiler" build . --stdlib "$stdlib" --target windows/amd64 --runtime none -o fixture.dll)
check_image project/fixture.dll
"$mld" --pe --entry entry -o client.exe client.obj project/fixture.lib kernel.lib

if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
	for image in fixture.dll archive.dll project/fixture.dll; do
		mkdir -p run
		cp "$image" run/fixture.dll
		cp client.exe run/client.exe
		status=0
		"$WINDOWS_AMD64_RUNNER" "$work/run/client.exe" || status=$?
		test "$status" -eq 73
	done
fi
