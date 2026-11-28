#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=$1
stdlib=$2
work=$3
clang=$4
readobj=$(sh "$root/scripts/llvm-tool.sh" llvm-readobj)

mkdir -p "$work/sdk"
cd "$work"
cat > vendor.c <<'C'
int vendor_count;
int vendor_base = 37;
__attribute__((visibility("hidden"))) int vendor_hidden(void) { return 0; }
__declspec(dllexport) int vendor_explicit(void) { return 1; }
int vendor_read(void) { return vendor_count + vendor_base; }
C
"$clang" --target=x86_64-w64-windows-gnu -fcommon -ffunction-sections -c vendor.c -o vendor.obj
cat > library.meh <<'MEH'
fn Keep() int64 { ret 1 }
MEH
cat > mehkfile <<'MEHK'
@inc mehk
@inc os
fn targets()
{
	p = mehk.Project("win/automatic-exports")
	dll = p.SharedLibrary("mixed")
	dll.Source("library.meh")
	flags = "vendor.obj"
	value, present = os.Getenv("MEH_TEST_AUTO_EXPORTS")
	if present and value == "1" { flags += " --export-all-symbols" }
	dll.LinkFlags("release", flags)
	mehk.AddProject(p)
}
MEHK

build_dll() {
	MEH_TEST_AUTO_EXPORTS=$1 "$compiler" build . --stdlib "$stdlib" --target windows/amd64 --runtime none -o mixed.dll
}
check_explicit() {
	"$readobj" --coff-exports mixed.dll > explicit.txt
	grep -Fq 'Name: mixed.Keep' explicit.txt
	grep -Fq 'Name: vendor_explicit' explicit.txt
	if grep -Eq 'Name: vendor_(base|count|hidden|read)$' explicit.txt; then exit 1; fi
}

build_dll 0 > explicit.log 2>&1
check_explicit
build_dll 0 > explicit-warm.log 2>&1
grep -Fq 'up to date (cached)' explicit-warm.log
cp mixed.dll explicit.dll

build_dll 1 > enabled.log 2>&1
if grep -Fq 'up to date (cached)' enabled.log; then exit 1; fi
if cmp -s explicit.dll mixed.dll; then exit 1; fi
"$readobj" --coff-exports mixed.dll > enabled.txt
for name in mixed.Keep vendor_base vendor_count vendor_explicit vendor_read; do
	grep -Fqx "  Name: $name" enabled.txt
done
if grep -Fq 'Name: vendor_hidden' enabled.txt; then exit 1; fi
for suffix in dll lib h; do mv "mixed.$suffix" "enabled.$suffix"; done
build_dll 1 > enabled-warm.log 2>&1
grep -Fq 'up to date (cached)' enabled-warm.log
for suffix in dll lib h; do cmp "mixed.$suffix" "enabled.$suffix"; done

cat > consumer.c <<'C'
__declspec(dllimport) extern int vendor_base;
__declspec(dllimport) extern int vendor_count;
__declspec(dllimport) int vendor_read(void);
int verify(void) { vendor_count = 73 - vendor_base; return vendor_read(); }
C
cat > consumer.meh <<'MEH'
@link windows mixed
@impl c verify "consumer.c"
extern fn verify() int32
fn main() int64 { ret int64(verify()) }
MEH
"$compiler" build consumer.meh --stdlib "$stdlib" --target windows/amd64 --runtime none \
	--cc "$clang" --sysroot "$work/sdk" -o consumer.exe
"$readobj" --coff-imports consumer.exe > consumer.txt
grep -Fq 'Name: mixed.dll' consumer.txt
for name in vendor_base vendor_count vendor_read; do grep -Fq "Symbol: $name " consumer.txt; done
if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
	result=0
	"$WINDOWS_AMD64_RUNNER" "$PWD/consumer.exe" || result=$?
	test "$result" -eq 73
fi

build_dll 0 > disabled.log 2>&1
if grep -Fq 'up to date (cached)' disabled.log; then exit 1; fi
check_explicit

mkdir hosted
cp mehkfile vendor.obj hosted/
cat > hosted/library.meh <<'MEH'
@inc strings
mut count:int64
class Boot
{
	value:int64
	fn init(value:int64) { self.value = value; count += 1 }
}
mut boot:Boot = new Boot(71)
fn Keep(value:string) int64
{
	if strings.HasPrefix(value, "pre") { ret boot.value + count }
	ret 0
}
MEH
(
	cd hosted
	for mode in 0 1; do
		MEH_TEST_AUTO_EXPORTS=$mode "$compiler" build . --stdlib "$stdlib" --target windows/amd64 \
			--runtime full --shared-runtime external --static-stdlib -o mixed.dll
		"$readobj" --coff-exports mixed.dll | awk '/Name:/ {print $2}' > "$mode.txt"
	done
	"$readobj" --coff-imports mixed.dll > imports.txt
	grep -Fq 'Name: meh_runtime_full.dll' imports.txt
	grep -Fq 'Symbol: InitOnceExecuteOnce' imports.txt
	grep -Fxq 'mixed.Keep' 0.txt
	{
		cat 0.txt
		printf '%s\n' vendor_base vendor_count vendor_read
	} | LC_ALL=C sort > expected.txt
	LC_ALL=C sort 1.txt > actual.txt
	cmp expected.txt actual.txt
)
