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
printf 'inline int add(int n) { return n + 13; }\n' > shared.h
cat > provider.cc <<'CPP'
#include "shared.h"
extern "C" int left() { return add(22); }
CPP
cat > main.cc <<'CPP'
#include "shared.h"
extern "C" int left();
extern "C" void ExitProcess(unsigned);
extern "C" void entry() { ExitProcess(left() + add(25)); }
CPP
for source in provider main; do
	"$clang" --target=x86_64-w64-windows-gnu -O0 -g0 -ffunction-sections -c "$source.cc" -o "$source.obj"
done
printf 'LIBRARY KERNEL32.dll\nEXPORTS\n ExitProcess\n' > kernel.def
"$llvm_bin/llvm-dlltool" -m i386:x86-64 -d kernel.def -l kernel.lib
"$llvm_bin/llvm-ar" rcs provider.lib provider.obj
"$mld" --pe --entry entry -o direct.exe provider.obj main.obj kernel.lib
"$mld" --pe --entry entry -o archive.exe main.obj provider.lib kernel.lib

for image in direct.exe archive.exe; do
	"$readobj" --unwind "$image" > unwind.txt
	test "$(grep -c 'RuntimeFunction {' unwind.txt)" = 3
	if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
		status=0
		"$WINDOWS_AMD64_RUNNER" "$work/$image" || status=$?
		test "$status" -eq 73
	fi
done
