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
printf 'inline int add_offset(int n) { return n + 13; }\n' > shared.h
cat > provider.cc <<'CPP'
#include "shared.h"
extern "C" int left() { return add_offset(22); }
CPP
cat > main.cc <<'CPP'
#include "shared.h"
extern "C" int left();
extern "C" void ExitProcess(unsigned);
extern "C" void entry() { ExitProcess(left() + add_offset(25)); }
CPP
printf 'LIBRARY KERNEL32.dll\nEXPORTS\n ExitProcess\n' > kernel.def
"$llvm_bin/llvm-dlltool" -m i386:x86-64 -d kernel.def -l kernel.lib
for debug in g0 gdwarf; do
	for source in provider main; do
		"$clang" --target=x86_64-w64-windows-gnu -O0 "-$debug" -ffunction-sections -c "$source.cc" -o "$source-$debug.obj"
	done
	"$llvm_bin/llvm-ar" rcs "provider-$debug.lib" "provider-$debug.obj"
	"$mld" --pe --entry entry -o "direct-$debug.exe" "provider-$debug.obj" "main-$debug.obj" kernel.lib
	"$mld" --pe --entry entry --profile-symbols -o "archive-$debug.exe" "main-$debug.obj" "provider-$debug.lib" kernel.lib
done

for image in direct-g0.exe archive-g0.exe direct-gdwarf.exe archive-gdwarf.exe; do
	"$readobj" --unwind "$image" > unwind.txt
	test "$(grep -c 'RuntimeFunction {' unwind.txt)" = 3
	if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
		status=0
		"$WINDOWS_AMD64_RUNNER" "$work/$image" || status=$?
		test "$status" -eq 73
	fi
done
for image in direct-gdwarf.exe archive-gdwarf.exe; do
	"$readobj" --sections "$image" > sections.txt
	grep -Fq 'Name: .debug_info ' sections.txt
	grep -Fq 'Name: .debug_line ' sections.txt
	"$llvm_bin/llvm-dwarfdump" --verify "$image"
done
"$readobj" --symbols archive-gdwarf.exe | grep -Fq 'Name: _Z10add_offseti'
