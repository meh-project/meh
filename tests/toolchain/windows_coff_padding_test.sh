#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=$1
stdlib=$2
mld=$3
work=$4
clang=$5
readobj=$(sh "$root/scripts/llvm-tool.sh" llvm-readobj)

mkdir -p "$work/control" "$work/padded"
cd "$work"
cat > input.s <<'ASM'
.text
	.quad probe
.globl probe
probe:
	movl answer(%rip), %eax
	retq
.data
answer:
	.long 73
ASM
sed 's/\.quad probe/.quad 0/' input.s > control.s
"$clang" --target=x86_64-pc-windows-msvc -c control.s -o control.obj
"$clang" --target=x86_64-pc-windows-msvc -c input.s -o padded.obj
at=$("$readobj" --sections padded.obj | awk '$1 == "PointerToRelocations:" && $2 != "0x0" { print $2; exit }')
# Use deliberately unused values for the offset and symbol index of the no-op.
printf '\377\377\377\377\377\377\377\377\000\000' |
	dd of=padded.obj bs=1 seek="$((at))" conv=notrunc 2>/dev/null
for mode in control padded; do
	"$mld" --pe --dll --export probe -o "$mode/probe.dll" "$mode.obj"
done
cmp control/probe.dll padded/probe.dll

cp padded.obj bad-symbol.obj
printf '\377\377\377\377' | dd of=bad-symbol.obj bs=1 seek="$((at + 14))" conv=notrunc 2>/dev/null
if "$mld" --pe --dll --export probe -o bad.dll bad-symbol.obj > invalid.log 2>&1; then exit 1; fi
grep -Fq 'invalid or unsupported relocation in .text' invalid.log
cp padded.obj bad-table.obj
# NumberOfRelocations in the first section header of the ordinary COFF fixture.
printf '\376\377' | dd of=bad-table.obj bs=1 seek=52 conv=notrunc 2>/dev/null
if "$mld" --pe --dll --export probe -o bad.dll bad-table.obj > invalid.log 2>&1; then exit 1; fi
grep -Fq 'invalid relocation table' invalid.log

cat > padded/main.meh <<'MEH'
@link windows probe
extern fn probe() int32
fn main() int64 { ret int64(probe()) }
MEH
(cd padded && "$compiler" build main.meh --stdlib "$stdlib" --target windows/amd64 --runtime none -o client.exe)
if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
	status=0
	"$WINDOWS_AMD64_RUNNER" "$work/padded/client.exe" || status=$?
	test "$status" -eq 73
fi
