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
ar="$(dirname "$readobj")/llvm-ar"

mkdir -p "$work/project"
cd "$work"
cat > backing.c <<'C'
__declspec(dllexport) int step(void) { return 2; }
__declspec(dllexport) int value = 1;
C
cat > vendor.c <<'C'
__declspec(dllexport) int direct(void) { return 31; }
__declspec(dllexport) int counter = 38;
__declspec(dllexport) int unused(void) { return 0; }
C
cat > vendor.def <<'DEF'
LIBRARY vendor.dll
EXPORTS
	forwarded = backing.step
	forwarded_data = backing.value
DEF
cat > client.c <<'C'
void ExitProcess(unsigned);
int direct(void);
int forwarded(void);
__declspec(dllimport) extern int counter;
__declspec(dllimport) extern int forwarded_data;
void entry(void) { ExitProcess(direct() + ++counter + forwarded() + forwarded_data); }
C
for source in backing vendor client; do
	"$clang" --target=x86_64-pc-windows-msvc -O2 -c "$source.c" -o "$source.obj"
done
"$mld" --pe --dll -o backing.dll backing.obj
"$mld" --pe --dll --def vendor.def -o vendor.dll vendor.obj
mv vendor.lib vendor-imports.lib
rm backing.lib
printf 'LIBRARY KERNEL32.dll\nEXPORTS\n ExitProcess\n' > kernel.def
"$dlltool" -m i386:x86-64 -d kernel.def -l kernel.lib

check_imports() {
	"$readobj" --coff-imports "$1" > imports.txt
	grep -Fq 'Name: vendor.dll' imports.txt
	for symbol in direct forwarded counter forwarded_data; do
		grep -Fq "Symbol: $symbol " imports.txt
	done
	if grep -Eq 'Symbol: unused |Name: backing.dll' imports.txt; then exit 1; fi
}
"$mld" --pe --entry entry -o standalone.exe client.obj vendor.dll backing.dll kernel.lib
check_imports standalone.exe
if "$mld" --pe --entry entry -o invalid.exe client.obj standalone.exe kernel.lib > invalid.log 2>&1; then exit 1; fi
grep -Fq 'expected an AMD64 DLL' invalid.log
test ! -e invalid.exe

cat > reexport.c <<'C'
#pragma comment(linker, "/export:proxy_call=direct")
#pragma comment(linker, "/export:proxy_counter_slot=__imp_counter,DATA")
C
cat > reexport-client.c <<'C'
void ExitProcess(unsigned);
__declspec(dllimport) int proxy_call(void);
__declspec(dllimport) extern int *proxy_counter_slot;
void entry(void) { ExitProcess(proxy_call() + (*proxy_counter_slot += 4)); }
C
for source in reexport reexport-client; do
	"$clang" --target=x86_64-pc-windows-msvc -O2 -c "$source.c" -o "$source.obj"
done
for mode in archive direct; do
	input=vendor-imports.lib
	if [ "$mode" = direct ]; then input=vendor.dll; fi
	"$mld" --pe --dll -o "reexport-$mode.dll" reexport.obj "$input"
	"$readobj" --coff-exports --coff-imports "reexport-$mode.dll" > "reexport-$mode.txt"
	for name in proxy_call proxy_counter_slot; do grep -Fq "Name: $name" "reexport-$mode.txt"; done
	grep -Fq 'Name: vendor.dll' "reexport-$mode.txt"
	for name in direct counter; do grep -Fq "Symbol: $name " "reexport-$mode.txt"; done
	"$mld" --pe --entry entry -o "reexport-$mode.exe" reexport-client.obj "reexport-$mode.lib" kernel.lib
done

cat > mingw.c <<'C'
void ExitProcess(unsigned);
extern int counter;
void entry(void) { ExitProcess(34 + ++counter); }
C
"$clang" --target=x86_64-w64-windows-gnu -O2 -c mingw.c -o mingw.obj
"$readobj" --relocations mingw.obj | grep -Fq 'IMAGE_REL_AMD64_ADDR64 counter'
for input in vendor.dll vendor-imports.lib; do
	"$mld" --pe --entry entry -o "mingw-$input.exe" mingw.obj "$input" kernel.lib
	"$readobj" --coff-imports "mingw-$input.exe" | grep -Fq 'Symbol: counter '
done
printf 'int counter = 58;\n' > local.c
"$clang" --target=x86_64-pc-windows-msvc -c local.c -o local.obj
"$ar" rcs local.lib local.obj
"$mld" --pe --entry entry -o mingw-local.exe mingw.obj vendor.dll local.lib kernel.lib
if "$readobj" --coff-imports mingw-local.exe | grep -Fq 'Name: vendor.dll'; then exit 1; fi

"$clang" --target=x86_64-pc-windows-msvc -O2 -c mingw.c -o direct-data.obj
if "$mld" --pe --entry entry -o direct-data.exe direct-data.obj vendor.dll kernel.lib > direct-data.log 2>&1; then exit 1; fi
grep -Fq 'undefined or discarded symbol counter' direct-data.log
test ! -e direct-data.exe

cp vendor.dll project/vendor.dll
cat > project/main.meh <<'MEH'
fn main() int64 { ret 0 }
MEH
cat > project/mehkfile <<'MEHK'
@inc mehk
fn targets()
{
	p = mehk.Project("win/direct-dll")
	app = p.Binary("compiled")
	app.Source("main.meh")
	app.LinkFlags("release", "/ENTRY:entry ../client.obj vendor.dll ../kernel.lib")
	mehk.AddProject(p)
}
MEHK
build_project() (
	cd project
	"$compiler" build . --stdlib "$stdlib" --target windows/amd64 --runtime none -o "${1:-compiled.exe}"
)
build_project
check_imports project/compiled.exe
mkdir revised
sed 's/return 31/return 32/' vendor.c > revised/vendor.c
"$clang" --target=x86_64-pc-windows-msvc -O2 -c revised/vendor.c -o revised/vendor.obj
"$mld" --pe --dll --def vendor.def -o revised/vendor.dll revised/vendor.obj
build_project > warm.log 2>&1
grep -Fq 'up to date (cached)' warm.log
cp revised/vendor.dll project/vendor.dll
build_project > changed.log 2>&1
if grep -Fq 'up to date (cached)' changed.log; then exit 1; fi
check_imports project/compiled.exe

sed 's/client\.obj/mingw.obj/' project/mehkfile > project/updated
mv project/updated project/mehkfile
build_project compiled-mingw.exe
"$readobj" --coff-imports project/compiled-mingw.exe | grep -Fq 'Symbol: counter '

if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
	cp backing.dll project/backing.dll
	for fixture in 'standalone.exe 73' 'project/compiled.exe 74' 'project/compiled-mingw.exe 73' 'mingw-vendor.dll.exe 73' 'mingw-vendor-imports.lib.exe 73' 'mingw-local.exe 93' 'reexport-archive.exe 73' 'reexport-direct.exe 73'; do
		set -- $fixture
		status=0
		"$WINDOWS_AMD64_RUNNER" "$work/$1" || status=$?
		if [ "$status" -ne "$2" ]; then
			printf 'Direct DLL fixture %s returned %s (expected %s)\n' "$1" "$status" "$2" >&2
			exit 1
		fi
	done
fi
