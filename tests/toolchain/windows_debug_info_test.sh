#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=$1
stdlib=$2
work=$3
clang=$4
dump=$(sh "$root/scripts/llvm-tool.sh" llvm-dwarfdump)
symbolizer=$(sh "$root/scripts/llvm-tool.sh" llvm-symbolizer)
readobj=$(sh "$root/scripts/llvm-tool.sh" llvm-readobj)

mkdir -p "$work/pure" "$work/mixed" "$work/sdk" "$work/provider" "$work/static"
cd "$work"
build() {
	"$compiler" build "$@" --stdlib "$stdlib" --target windows/amd64 --runtime none --debug-info
}
check_source() {
	"$dump" --name="$2" "$1" > "$1.$2.info"
	address=$(awk '/DW_AT_low_pc/ { gsub(/[()]/, "", $2); print $2; exit }' "$1.$2.info")
	test -n "$address"
	"$symbolizer" --obj="$1" "$address" > "$1.$2.symbol"
	grep -Fxq "$2" "$1.$2.symbol"
	grep -Fq "$3:$4:" "$1.$2.symbol"
}
cat > pure/main.meh <<'MEH'
fn pureValue() int64
{
	ret 73
}
fn main() int64 { ret pureValue() }
MEH
build pure/main.meh -o pure.exe
"$dump" --verify pure.exe
check_source pure.exe pureValue pure/main.meh 1
"$readobj" --sections --unwind pure.exe > pure.txt
grep -Fq 'Name: .debug_info ' pure.txt
grep -Fq 'Name: .debug_line ' pure.txt
grep -Fq 'IMAGE_SCN_MEM_DISCARDABLE' pure.txt
grep -Fq 'UnwindInfoAddress:' pure.txt

cat > mixed/main.meh <<'MEH'
@impl c native_value "native.c"
extern fn native_value() int64
fn mehValue() int64
{
	ret 31 + native_value()
}
fn main() int64 { ret mehValue() }
MEH
cat > mixed/native.c <<'C'
long long native_value(void)
{
	return 42;
}
C
build mixed/main.meh --sysroot "$work/sdk" --cc "$clang" -o mixed.exe
"$dump" --verify mixed.exe
check_source mixed.exe mehValue mixed/main.meh 3
check_source mixed.exe native_value mixed/native.c 3
cp mixed.exe mixed-cold.exe
rm mixed.exe
build mixed/main.meh --sysroot "$work/sdk" --cc "$clang" -o mixed.exe > warm.log 2>&1
grep -Fq 'up to date (cached)' warm.log
cmp mixed.exe mixed-cold.exe

cat > provider/mehkfile <<'MEHK'
@inc mehk
fn targets()
{
	p = mehk.Project("win/debug-info")
	dll = p.SharedLibrary("values")
	dll.Source("values.meh")
	mehk.AddProject(p)
}
MEHK
printf 'fn Value() int64 { ret 73 }\n' > provider/values.meh
(cd provider && build . -o ../values.dll)
"$dump" --verify values.dll
check_source values.dll Value values.meh 1
cat > main.meh <<'MEH'
@dynlib "values.dll"
extern fn Value() int64
fn main() int64 { ret Value() }
MEH
build main.meh -o client.exe
cp provider/values.meh static/
sed 's/SharedLibrary/StaticLibrary/' provider/mehkfile > static/mehkfile
(cd static && build . -o values.lib)
"$readobj" --sections --relocations static/values.lib > static.txt
grep -Fq 'Name: .debug_info ' static.txt
grep -Fq 'IMAGE_REL_AMD64_SECREL' static.txt
if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
	for image in pure.exe mixed.exe client.exe; do
		result=0
		"$WINDOWS_AMD64_RUNNER" "$work/$image" || result=$?
		test "$result" -eq 73
	done
fi
