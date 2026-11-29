#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
if [ "$#" -lt 1 ] || [ "$#" -gt 2 ]; then
	printf '%s\n' 'usage: windows_native_test.sh COMPILER [STDLIB]' \
		'Run in an AMD64 Windows POSIX shell or set WINDOWS_AMD64_RUNNER to a launcher for native AMD64 Windows.' \
		'The launcher must share the working directory and pass the environment and exit status.' >&2
	exit 2
fi
compiler=$1
stdlib=${2:-$root/stdlib}
case "$compiler" in /*|[A-Za-z]:*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*|[A-Za-z]:*) ;; *) stdlib="$PWD/$stdlib" ;; esac
export WINDOWS_AMD64_RUNNER="${WINDOWS_AMD64_RUNNER:-env}"
readobj=$(sh "$root/scripts/llvm-tool.sh" llvm-readobj)
llvm_bin=$(dirname "$readobj")
llvm_suffix=
case "$readobj" in *.exe) llvm_suffix=.exe ;; esac
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-windows-native.XXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
export MEH_CACHE_DIR="$work/cache"

mkdir "$work/runner"
cat > "$work/check.c" <<'C'
void *GetModuleHandleA(const char *name);
void *GetProcAddress(void *module, const char *name);
void *GetCurrentProcess(void);
typedef int (*machine_info)(void *process, unsigned short *machine, unsigned short *native);

int runner_status(void)
{
	void *ntdll = GetModuleHandleA("ntdll.dll");
	if (!ntdll) return 1;
	if (GetProcAddress(ntdll, "wine_get_version")) return 2;
	void *kernel = GetModuleHandleA("kernel32.dll");
	if (!kernel) return 1;
	machine_info query = (machine_info)GetProcAddress(kernel, "IsWow64Process2");
	unsigned short machine, native;
	if (!query || !query(GetCurrentProcess(), &machine, &native)) return 1;
	return machine == 0 && native == 0x8664 ? 73 : 3;
}
C
printf 'LIBRARY KERNEL32.dll\nEXPORTS\n GetModuleHandleA\n GetProcAddress\n GetCurrentProcess\n' > "$work/runner/kernel.def"
"$llvm_bin/llvm-dlltool$llvm_suffix" -m i386:x86-64 -d "$work/runner/kernel.def" -l "$work/runner/kernel.lib"
clang --target=x86_64-pc-windows-msvc -c "$work/check.c" -o "$work/check.obj"
"$llvm_bin/llvm-ar$llvm_suffix" rcs "$work/runner/check.lib" "$work/check.obj"
cat > "$work/runner/marker.s" <<'ASM'
.text
.globl windows_path_marker
windows_path_marker:
	movl $17, %eax
	retq
ASM
cat > "$work/runner/main.meh" <<'MEH'
@link windows check
@link windows kernel
@asm windows/amd64 "marker.s"
extern fn runner_status() int32
extern fn windows_path_marker() int64
fn main() int64
{
	if windows_path_marker() != 17 { ret 4 }
	ret int64(runner_status())
}
MEH
"$compiler" build "$work/runner/main.meh" --stdlib "$stdlib" --target windows/amd64 \
	--runtime none -o "$work/runner/check.exe"
code=0
"$WINDOWS_AMD64_RUNNER" "$work/runner/check.exe" || code=$?
case "$code" in
	73) ;;
	2) printf 'Native Windows AMD64 tests require Windows. The runner uses Wine or CrossOver.\n' >&2; exit 1 ;;
	3) printf 'Native Windows AMD64 tests require a native x64 Windows process.\n' >&2; exit 1 ;;
	*) printf 'Could not verify the native Windows AMD64 runner. The probe returned %s.\n' "$code" >&2; exit 1 ;;
esac

"$compiler" build "$root/tests/toolchain/net_unix.meh" --stdlib "$stdlib" --target windows/amd64 \
	--runtime full --static-runtime --static-stdlib -o "$work/unix.exe"
(unset TMPDIR; "$WINDOWS_AMD64_RUNNER" "$work/unix.exe")
sh "$root/tests/toolchain/windows_profile_test.sh" "$compiler" "$stdlib" "$work/profiler" --require-thread-cpu
printf 'ok native Windows AMD64 Unix sockets and thread CPU sampling\n'
