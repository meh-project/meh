#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
mld=$1
work=$2
clang=$3
readobj=$(sh "$root/scripts/llvm-tool.sh" llvm-readobj)
dlltool="$(dirname "$readobj")/llvm-dlltool"

mkdir -p "$work"
cd "$work"
cat > vendor.c <<'C'
__declspec(dllexport) int counter[3] = { 1, 72, 2 };
C
cat > client.c <<'C'
void ExitProcess(unsigned);
void _pei386_runtime_relocator(void);
extern int counter[3];
int *selected = &counter[1];
#ifdef AS_DLL
int dll_entry(void *module, unsigned reason, void *reserved) {
	if (reason == 1)
		_pei386_runtime_relocator();
	return 1;
}
__declspec(dllexport) int answer(void) { return *selected + counter[0]; }
#else
void entry(void) {
#ifdef WITH_RELOCATOR
	_pei386_runtime_relocator();
#endif
	ExitProcess(*selected + counter[0]);
}
#endif
C
cat > startup.c <<'C'
/* Exercise the MinGW v2 list ABI using a writable 64-bit target. */
void ExitProcess(unsigned);
extern const unsigned __RUNTIME_PSEUDO_RELOC_LIST__[];
extern const unsigned __RUNTIME_PSEUDO_RELOC_LIST_END__[];
extern char __ImageBase[];
void _pei386_runtime_relocator(void) {
	typedef unsigned long long address;
	const unsigned *record = __RUNTIME_PSEUDO_RELOC_LIST__;
	address bytes = (address)__RUNTIME_PSEUDO_RELOC_LIST_END__ - (address)record;
#ifdef WITHOUT_IMPORTS
	if (bytes != 12 || record[0] || record[1] || record[2] != 1)
		ExitProcess(99);
#else
	if (bytes != 24 || record[0] || record[1] || record[2] != 1 || record[5] != 64)
		ExitProcess(99);
	address slot = (address)__ImageBase + record[3];
	address *target = (address *)((address)__ImageBase + record[4]);
	*target += *(const address *)slot - slot;
#endif
}
C
compile() {
	"$clang" --target=x86_64-w64-windows-gnu -O2 -c "$@"
}
compile vendor.c -o vendor.obj
compile client.c -o no-startup.obj
compile client.c -DWITH_RELOCATOR -o client.obj
compile client.c -DAS_DLL -o dll-client.obj
compile startup.c -o startup.obj
compile startup.c -DWITHOUT_IMPORTS -o startup-local.obj
cat > fallback.c <<'C'
/* MinGW archives supply these defaults for linkers without a pseudo table. */
char __RUNTIME_PSEUDO_RELOC_LIST__, __RUNTIME_PSEUDO_RELOC_LIST_END__;
C
compile fallback.c -o fallback.obj
"$(dirname "$readobj")/llvm-ar" rcs startup.lib startup.obj fallback.obj
printf 'int counter[3] = { 1, 72, 2 };\n' > local.c
compile local.c -o local.obj
"$mld" --pe --dll -o vendor.dll vendor.obj
printf 'LIBRARY KERNEL32.dll\nEXPORTS\n ExitProcess\n' > kernel.def
"$dlltool" -m i386:x86-64 -d kernel.def -l kernel.lib

if "$mld" --pe --entry entry -o no-startup.exe no-startup.obj vendor.dll kernel.lib > no-startup.log 2>&1; then exit 1; fi
grep -Fq 'undefined or discarded symbol counter' no-startup.log
test ! -e no-startup.exe

for input in vendor.dll vendor.lib; do
	"$mld" --pe --entry entry -o "from-$input.exe" client.obj startup.lib "$input" kernel.lib
done
"$mld" --pe --entry entry -o local.exe client.obj startup-local.obj local.obj vendor.dll kernel.lib
"$mld" --pe --dll --entry dll_entry -o client.dll dll-client.obj startup.obj vendor.dll kernel.lib
cat > launch.c <<'C'
void ExitProcess(unsigned);
__declspec(dllimport) int answer(void);
void entry(void) { ExitProcess(answer()); }
C
compile launch.c -o launch.obj
"$mld" --pe --entry entry -o launch.exe launch.obj client.lib kernel.lib
for image in from-vendor.dll.exe from-vendor.lib.exe; do
	"$readobj" --coff-imports "$image" | grep -Fq 'Symbol: counter '
	"$readobj" --coff-basereloc "$image" | grep -Fq 'Type: DIR64'
done
if "$readobj" --coff-imports local.exe | grep -Fq 'Name: vendor.dll'; then exit 1; fi
if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
	for image in from-vendor.dll.exe from-vendor.lib.exe local.exe launch.exe; do
		status=0
		"$WINDOWS_AMD64_RUNNER" "$work/$image" || status=$?
		test "$status" -eq 73
	done
fi
