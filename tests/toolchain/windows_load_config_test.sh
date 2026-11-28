#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=$1
stdlib=$2
mld=$3
work=$4
clang=${5:-$(command -v clang)}
readobj=$(sh "$root/scripts/llvm-tool.sh" llvm-readobj)
llvm_bin=$(dirname "$readobj")

mkdir -p "$work/project"
cd "$work"
cat > config.s <<'ASM'
.data
.p2align 3
cookie:
	.quad 0x2b992ddfa232
.section .meta,"dr"
	.long 7
.section .rdata,"dr"
.p2align 3
.globl _load_config_used
_load_config_used:
	.long 96
	.zero 74
	.short 0x1000
	.quad 0
	.quad cookie
ASM
cat > sdk.s <<'ASM'
.section .rdata,"dr"
.p2align 3
.globl _load_config_used
_load_config_used:
	.long 280
	.zero 124
	.quad __guard_fids_table
	.quad __guard_fids_count
	.long __guard_flags
	.zero 12
	.quad __guard_iat_table
	.quad __guard_iat_count
	.quad __guard_longjmp_table
	.quad __guard_longjmp_count
	.zero 56
	.quad __enclave_config
	.quad 0
	.quad __guard_eh_cont_table
	.quad __guard_eh_cont_count
ASM
cat > inspect.c <<'C'
__declspec(dllimport) void ExitProcess(unsigned);
extern unsigned char __ImageBase;
int check(void)
{
	const unsigned char *base = &__ImageBase;
	const unsigned char *optional = base + *(const unsigned *)(base + 60) + 24;
	const unsigned *directory = (const unsigned *)(optional + 112 + 80);
	if (!directory[0] || directory[1] != EXPECT_SIZE) return 1;
	const unsigned char *record = base + directory[0];
	if (*(const unsigned *)record != directory[1]) return 2;
	if (*(const unsigned short *)(record + 78) != EXPECT_FLAGS) return 3;
	unsigned long long cookie = *(const unsigned long long *)(record + 88);
	if (EXPECT_SIZE == 96)
	{
		unsigned long long start = (unsigned long long)base;
		if (cookie < start || cookie - start >= *(const unsigned *)(optional + 56)) return 4;
	}
	else if (cookie) return 5;
	return 73;
}
void entry(void) { ExitProcess(check()); }
C
cat > library_client.c <<'C'
__declspec(dllimport) int check(void);
__declspec(dllimport) void ExitProcess(unsigned);
void entry(void) { ExitProcess(check()); }
C
printf 'LIBRARY KERNEL32.dll\nEXPORTS\n ExitProcess\n' > kernel.def
"$llvm_bin/llvm-dlltool" -m i386:x86-64 -d kernel.def -l kernel.lib
target=x86_64-pc-windows-msvc
"$clang" --target="$target" -c config.s -o config.obj
"$clang" --target="$target" -c sdk.s -o sdk.obj
"$llvm_bin/llvm-ar" rcs configuration.lib config.obj
"$llvm_bin/llvm-ar" rcs sdk.lib sdk.obj
"$clang" --target="$target" -DEXPECT_SIZE=96 -DEXPECT_FLAGS=0x1000 -c inspect.c -o authored.obj
"$clang" --target="$target" -DEXPECT_SIZE=96 -DEXPECT_FLAGS=0x800 -c inspect.c -o override.obj
"$clang" --target="$target" -DEXPECT_SIZE=112 -DEXPECT_FLAGS=0x800 -c inspect.c -o generated.obj
"$clang" --target="$target" -c library_client.c -o library_client.obj

"$mld" --pe --entry entry -o archive.exe authored.obj kernel.lib configuration.lib
"$mld" --pe --entry entry --merge .rdata=.meta --dependent-load-flag 0x800 \
	-o override.exe override.obj kernel.lib config.obj
"$mld" --pe --entry entry --dependent-load-flag 2048 -o generated.exe generated.obj kernel.lib
"$mld" --pe --entry entry --dependent-load-flag 0 -o clear.exe authored.obj kernel.lib config.obj
"$mld" --pe --entry entry -o absent.exe generated.obj kernel.lib
"$mld" --pe --entry entry -o sdk.exe generated.obj kernel.lib sdk.lib
"$mld" --pe --dll --export check --dependent-load-flag 0x800 -o policy.dll override.obj kernel.lib config.obj
"$mld" --pe --entry entry -o call-dll.exe library_client.obj kernel.lib policy.lib
for image in archive override generated clear absent sdk; do
	"$readobj" --file-headers --coff-load-config --coff-basereloc "$image.exe" > "$image.txt"
done
grep -Fq 'LoadConfigTableSize: 0x60' archive.txt
grep -Fq 'DependentLoadFlags: 0x1000' archive.txt
grep -Eq 'SecurityCookie: 0x[1-9A-Fa-f]' archive.txt
grep -Fq 'LoadConfigTableSize: 0x60' override.txt
grep -Fq 'DependentLoadFlags: 0x800' override.txt
grep -Fq 'Type: DIR64' override.txt
grep -Fq 'LoadConfigTableSize: 0x70' generated.txt
grep -Fq 'DependentLoadFlags: 0x800' generated.txt
grep -Fq 'DependentLoadFlags: 0x0' clear.txt
grep -Fq 'LoadConfigTableSize: 0x0' absent.txt
grep -Fq 'LoadConfigTableSize: 0x118' sdk.txt
grep -Fq 'GuardFlags [ (0x0)' sdk.txt
grep -Fq 'GuardCFFunctionTable: 0x0' sdk.txt
"$readobj" --coff-load-config policy.dll | grep -Fq 'DependentLoadFlags: 0x800'

printf '.section .rdata,"dr"\n.globl _load_config_used\n_load_config_used:\n.long 72\n.zero 68\n' > older.s
printf '.section .rdata,"dr"\n.zero 112\n' > adjacent.s
sed 's/\.long 96/.long 112/' config.s > oversized.s
for source in older adjacent oversized; do "$clang" --target="$target" -c "$source.s" -o "$source.obj"; done
"$mld" --pe --entry entry -o older.exe authored.obj kernel.lib older.obj
"$readobj" --file-headers older.exe | grep -Fq 'LoadConfigTableSize: 0x48'
if "$mld" --pe --entry entry --dependent-load-flag 0x800 -o invalid.exe authored.obj kernel.lib older.obj > older.log 2>&1; then exit 1; fi
grep -Fq '_load_config_used is too small for DependentLoadFlags' older.log
if "$mld" --pe --entry entry -o invalid.exe authored.obj kernel.lib oversized.obj adjacent.obj > oversized.log 2>&1; then exit 1; fi
grep -Fq 'invalid _load_config_used size for its COFF contribution' oversized.log
if "$mld" --pe --entry entry --section .rdata,W -o invalid.exe authored.obj kernel.lib config.obj > unreadable.log 2>&1; then exit 1; fi
grep -Fq '_load_config_used must be in a readable section' unreadable.log
if "$mld" --pe --entry entry --dependent-load-flag 65536 -o invalid.exe authored.obj kernel.lib > invalid.log 2>&1; then exit 1; fi
grep -Fq 'invalid DEPENDENTLOADFLAG value' invalid.log
test ! -e invalid.exe

cat > project/main.meh <<'MEH'
extern fn check() int32
fn main() int64 { ret int64(check()) }
MEH
cat > project/mehkfile <<'MEHK'
@inc mehk
fn targets()
{
	p = mehk.Project("win/dependent-load-flags")
	b = p.Binary("probe")
	b.Source("main.meh")
	b.LinkFlags("release", "../generated.obj ../kernel.lib /DependentLoadFlag:0x800")
	mehk.AddProject(p)
}
MEHK
(cd project && "$compiler" build . --stdlib "$stdlib" --target windows/amd64 --runtime none -o probe.exe)
"$readobj" --coff-load-config project/probe.exe | grep -Fq 'DependentLoadFlags: 0x800'
if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
	for image in archive.exe override.exe generated.exe call-dll.exe project/probe.exe; do
		result=0
		"$WINDOWS_AMD64_RUNNER" "$PWD/$image" || result=$?
		if [ "$result" -ne 73 ]; then
			printf 'Windows load configuration fixture %s returned %s (expected 73)\n' "$image" "$result" >&2
			exit 1
		fi
	done
fi
