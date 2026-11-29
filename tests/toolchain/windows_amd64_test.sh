#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: windows_amd64_test.sh COMPILER [STDLIB] [MLD]}
stdlib=${2:-$root/stdlib}
mld=${3:-}
readobj=$(sh "$root/scripts/llvm-tool.sh" llvm-readobj)
clang=$(command -v clang)
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-windows-amd64.XXXXXX")
cleanup() {
	status=$?
	if [ "$status" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then
		rm -rf "$work"
	else
		printf 'Windows AMD64 artefacts: %s\n' "$work" >&2
	fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

export MEH_CACHE_DIR="$work/cache"
mkdir -p "$work/console/offsets" "$work/mixed" "$work/sdk" "$work/provider" "$work/consumer" "$work/deny"
cat > "$work/deny/blocked" <<'SH'
#!/bin/sh
printf '%s\n' "$0" >> "$MEH_WINDOWS_TOOL_LOG"
exit 97
SH
chmod +x "$work/deny/blocked"
for tool in cc c++ clang clang++ as ld ld.lld lld-link lib llvm-lib llvm-as llc; do
	ln -s blocked "$work/deny/$tool"
done
export MEH_WINDOWS_TOOL_LOG="$work/tools.log"

build() {
	"$compiler" build "$@" --stdlib "$stdlib" --target windows/amd64 --runtime none
}
pure_build() {
	PATH="$work/deny:$PATH" build "$@"
}
run_windows() {
	if [ -z "${WINDOWS_AMD64_RUNNER:-}" ]; then return; fi
	code=0
	"$WINDOWS_AMD64_RUNNER" "$@" || code=$?
	if [ "$code" -ne 73 ]; then
		printf 'Windows fixture %s returned %s (expected 73)\n' "$1" "$code" >&2
		return 1
	fi
}

check_dll_cache() (
	stem=$1
	shift
	for suffix in dll lib h; do
		cp "$stem.$suffix" "$stem.saved.$suffix"
		rm "$stem.$suffix"
	done
	"$@" -o "$stem.dll" > "$stem-warm.log" 2>&1
	grep -Fq "$stem.dll: up to date (cached)" "$stem-warm.log" || { cat "$stem-warm.log" >&2; exit 1; }
	for suffix in dll lib h; do
		cmp "$stem.saved.$suffix" "$stem.$suffix"
		rm "$stem.saved.$suffix"
	done
)

cat > "$work/console/main.meh" <<'MEH'
@asm windows/amd64 "data.s"
@inc ./offsets
extern fn fixture() int64
fn main() int64 { ret fixture() + offsets.Offset() + offsets.Host() }
MEH
cat > "$work/console/offsets/offset_windows_x86_64.meh" <<'MEH'
@mod offsets
fn Offset() int64 { ret 0 }
MEH
cat > "$work/console/offsets/offset_windows.meh" <<'MEH'
@mod offsets
fn Offset() int64 { ret 1 }
MEH
cat > "$work/console/offsets/offset_linux_x86_64.meh" <<'MEH'
@mod offsets
fn Offset() int64 { ret 2 }
MEH
cat > "$work/console/offsets/host_windows.meh" <<'MEH'
@mod offsets
fn Host() int64 { ret 0 }
MEH
cat > "$work/console/data.s" <<'ASM'
.text
.globl fixture
fixture:
	movq proc(%rip), %rax
	jmp *%rax
target:
	movq $73, %rax
	retq
.section .rdata,"dr"
.p2align 3
proc:
	.quad target
ASM
MEHK_CACHE_REPORT="$work/console-built.status" pure_build "$work/console/main.meh" -o "$work/console.exe"
test "$(cat "$work/console-built.status")" = built
"$readobj" --file-headers --coff-imports --coff-basereloc --unwind "$work/console.exe" > "$work/console.txt"
grep -Fq 'IMAGE_FILE_MACHINE_AMD64' "$work/console.txt"
grep -Fq 'Symbol: ExitProcess' "$work/console.txt"
grep -Fq 'DIR64' "$work/console.txt"
grep -Fq 'ALLOC_SMALL size=40' "$work/console.txt"
run_windows "$work/console.exe"

pure_build "$root/tests/toolchain/fixtures/windows_scalar_globals/main.meh" -o "$work/scalar-globals.exe"
"$readobj" --sections "$work/scalar-globals.exe" > "$work/scalar-globals.txt"
awk '/Name: [.]data / { getline; data = $2 }
     /Name: [.]bss / { getline; bss = $2 }
     END { exit !(data == "0x14" && bss == "0x8") }' "$work/scalar-globals.txt"
run_windows "$work/scalar-globals.exe"

pure_build "$root/tests/toolchain/fixtures/windows_scalar_tuples/main.meh" -o "$work/scalar-tuples.exe"
run_windows "$work/scalar-tuples.exe"

build_c_bridge() {
	"$compiler" build "$root/tests/toolchain/fixtures/windows_c_bridge/main.meh" \
		--stdlib "$stdlib" --target windows/amd64 --runtime full --static-runtime --static-stdlib \
		--cc "$clang" --sysroot "$work/sdk" -o "$work/c-bridge.exe"
}
build_c_bridge
run_windows "$work/c-bridge.exe"
mv "$work/c-bridge.exe" "$work/c-bridge.saved.exe"
build_c_bridge > "$work/c-bridge-warm.log" 2>&1
grep -Fq 'c-bridge.exe: up to date (cached)' "$work/c-bridge-warm.log" || { cat "$work/c-bridge-warm.log" >&2; exit 1; }
cmp "$work/c-bridge.saved.exe" "$work/c-bridge.exe"

mkdir -p "$work/scalar-tuple-rejections/public"
cat > "$work/scalar-tuple-rejections/forward.meh" <<'MEH'
extern fn Foreign() int64, int64
fn forward() int64, int64 { ret Foreign() }
fn main() int64 { a, b = forward(); ret a + b }
MEH
cat > "$work/scalar-tuple-rejections/managed.meh" <<'MEH'
fn managed() string, int64 { ret "value", 73 }
fn main() int64 { _, n = managed(); ret n }
MEH
cat > "$work/scalar-tuple-rejections/public/mehkfile" <<'MEH'
@inc mehk
fn targets()
{
	p = mehk.Project("windows/scalar-tuple-export")
	dll = p.SharedLibrary("probe")
	dll.Source("main.meh")
	mehk.AddProject(p)
}
MEH
printf 'fn Export() int64, int64 { ret 7, 3 }\n' > "$work/scalar-tuple-rejections/public/main.meh"
(
	cd "$work/scalar-tuple-rejections"
	for case_name in forward managed public; do
		source="$case_name.meh"; output=probe.exe
		case "$case_name" in
			forward) diagnostic='multiple-result forwarding requires a direct private scalar call' ;;
			managed) diagnostic='native multiple assignment requires a checked raw lane' ;;
			public)
				source=public; output=probe.dll
				diagnostic="library export 'Export' requires a scalar C signature" ;;
		esac
		if pure_build "$source" -o "$output" > "$case_name.log" 2>&1; then exit 1; fi
		grep -Fq "$diagnostic" "$case_name.log" || { cat "$case_name.log" >&2; exit 1; }
		test ! -e "$output"
	done
)

cp "$work/console.exe" "$work/console-first.exe"
rm "$work/console.exe"
MEHK_CACHE_REPORT="$work/console-warm.status" pure_build "$work/console/main.meh" -o "$work/console.exe" > "$work/console-warm.log" 2>&1
test "$(cat "$work/console-warm.status")" = cached
grep -Fq 'up to date (cached)' "$work/console-warm.log"
cmp "$work/console-first.exe" "$work/console.exe"
sed 's/\$73/\$74/' "$work/console/data.s" > "$work/console/changed.s"
mv "$work/console/changed.s" "$work/console/data.s"
pure_build "$work/console/main.meh" -o "$work/console.exe" > "$work/console-changed.log" 2>&1
if grep -Fq 'up to date (cached)' "$work/console-changed.log" || cmp -s "$work/console-first.exe" "$work/console.exe"; then
	printf 'Windows executable cache did not invalidate changed assembly\n' >&2
	exit 1
fi

pure_build "$root/tests/toolchain/fixtures/windows_iff_wire/main.meh" -o "$work/iff-wire.exe"
run_windows "$work/iff-wire.exe"
pure_build "$root/tests/toolchain/fixtures/windows_enbu_wire/main.meh" -o "$work/enbu-wire.exe"
run_windows "$work/enbu-wire.exe"

for shape in addressed oversized nested unaddressed; do
	source="$work/record-$shape.meh"
	count=33
	case "$shape" in
		addressed) count=64 ;;
		oversized) count=65 ;;
		nested) count=32 ;;
	esac
	{
		if [ "$shape" = nested ]; then printf 'struct Child { value:uint64 }\n'; fi
		printf 'struct Wide {\n'
		if [ "$shape" = nested ]; then printf '\tchild:Child\n'; fi
		index=0
		while [ "$index" -lt "$count" ]; do
			printf '\tword%s:uint64\n' "$index"
			index=$((index+1))
		done
		printf '}\n'
		if [ "$shape" = unaddressed ]; then
			printf 'fn main() int64 { buffer = new Wide; ret int64(buffer.word0) }\n'
		elif [ "$shape" = addressed ]; then
			cat <<'MEH'
@unsafe fn main() int64
{
	buffer = new Wide
	address = rawAddr(buffer)
	if rawLoadU64(address, 504) != 0 { ret 1 }
	buffer.word63 = 73
	if rawLoadU64(address, 504) != 73 or rawLoadU64(address, 0) != 0 { ret 2 }
	rawStore64(address, 504, 41)
	if buffer.word63 != 41 { ret 3 }
	ret 73
}
MEH
		else
			printf '@unsafe fn main() int64 { buffer = new Wide; ret int64(rawLoadU64(rawAddr(buffer), 0)) }\n'
		fi
	} > "$source"
	if [ "$shape" = addressed ]; then
		pure_build "$source" -o "$work/record-$shape.exe"
		run_windows "$work/record-$shape.exe"
	else
		if pure_build "$source" -o "$work/record-$shape.exe" > "$work/record-$shape.log" 2>&1; then exit 1; fi
		grep -Fq 'record fields exceed the scalar frame bound' "$work/record-$shape.log"
	fi
done

cat > "$work/bad-raw-callback.meh" <<'MEH'
fn Receiver(first:uint64, second:uint64) {}
@unsafe fn main() int64
{
	rawCallFn(rawSymbolAddress("mehfn.Receiver"), uint64(0))
	ret 73
}
MEH
if pure_build "$work/bad-raw-callback.meh" -o "$work/bad-raw-callback.exe" > "$work/bad-raw-callback.log" 2>&1; then exit 1; fi
grep -Fq 'rawSymbolAddress requires a defined primary-global symbol or private raw callback' "$work/bad-raw-callback.log"

mkdir "$work/weak"
for target in target_a target_b; do
	cat > "$work/weak/$target.s" <<ASM
.text
.globl $target
$target:
	movl \$73, %eax
	retq
.weak fixture_hook
.set fixture_hook, $target
ASM
done
cat > "$work/weak/same.s" <<'ASM'
.globl target_a
.weak fixture_hook
.set fixture_hook, target_a
ASM
for target in target_a target_b same; do
	"$clang" --target=x86_64-unknown-windows-msvc -c "$work/weak/$target.s" -o "$work/weak/$target.obj"
done
for selection in discard largest; do
	padding=
	if [ "$selection" = largest ]; then padding='.space 32, 0x90'; fi
	cat > "$work/weak/$selection-winner.s" <<ASM
.section .text\$group,"xr",$selection,group_leader
.globl group_leader
group_leader:
	retq
	$padding
.text
.globl force_large
force_large:
	retq
ASM
	cat > "$work/weak/$selection-loser.s" <<ASM
.section .text\$group,"xr",$selection,group_leader
.globl group_leader
group_leader:
	retq
.globl group_fallback
group_fallback:
	movl \$1, %eax
	retq
.weak group_hook
.set group_hook, group_fallback
.text
.globl start
start:
	subq \$40, %rsp
	callq group_hook
	movl %eax, %ecx
	callq ExitProcess
.section .drectve,"yn"
.ascii " /include:force_large "
ASM
	for part in winner loser; do
		"$clang" --target=x86_64-pc-windows-msvc -c "$work/weak/$selection-$part.s" -o "$work/weak/$selection-$part.obj"
	done
done
cat > "$work/weak/replacement.s" <<'ASM'
.text
.globl group_fallback
group_fallback:
	movl $73, %eax
	retq
ASM
"$clang" --target=x86_64-pc-windows-msvc -c "$work/weak/replacement.s" -o "$work/weak/replacement.obj"
"$compiler" build "$root/tests/toolchain/fixtures/windows_coff_weak.meh" --stdlib "$stdlib" \
	--runtime full --static-runtime --static-stdlib -o "$work/weak/make-images"
"$work/weak/make-images" "$work/weak"
"$readobj" --symbols --relocations "$work/weak/weak.obj" > "$work/weak/symbols.txt"
grep -Fq 'StorageClass: WeakExternal' "$work/weak/symbols.txt"
grep -Fq 'IMAGE_REL_AMD64_REL32 fixture_hook' "$work/weak/symbols.txt"
run_windows "$work/weak/fallback.exe"
run_windows "$work/weak/no-library.exe"
run_windows "$work/weak/alias.exe"
run_windows "$work/weak/discarded-fallback.exe"
run_windows "$work/weak/displaced-fallback.exe"
if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
	for example in override search-library; do
		code=0
		"$WINDOWS_AMD64_RUNNER" "$work/weak/$example.exe" || code=$?
		if [ "$code" -ne 74 ]; then
			printf 'Weak symbol %s returned %s (expected 74)\n' "$example" "$code" >&2
			exit 1
		fi
	done
fi

mkdir "$work/weak/dll-client"
cp "$work/weak/weak_export.lib" "$work/weak/dll-client/"
cat > "$work/weak/dll-client/main.meh" <<'MEH'
@link windows weak_export
extern fn fixture_hook() int32
fn main() int64 { ret int64(fixture_hook()) }
MEH
pure_build "$work/weak/dll-client/main.meh" -o "$work/weak/dll-client.exe"
run_windows "$work/weak/dll-client.exe"

mkdir "$work/memory"
cp "$stdlib/runtime/asm/memory_windows_x86_64.s" "$work/memory/"
sed '1d' "$stdlib/runtime/coro_memory_windows_x86_64.meh" > "$work/memory/platform.meh"
cat > "$work/memory/main.meh" <<'MEH'
@asm windows/amd64 "memory_windows_x86_64.s"
extern fn meh_memmove_bytes(destination:uint64, source:uint64, count:uint64)
extern fn meh_memzero_bytes(destination:uint64, count:uint64)

@unsafe fn checkMemory() int64
{
	page = uint(RuntimePageSize)
	base = coroMemReserveArena(page * 2)
	if base == uint(0) { ret 1 }
	if coroMemCommit(base + page, page, 3) != 0 { ret 2 }
	if rawLoad64(base + page, 0) != 0 { ret 3 }
	rawStore64(base + page, int(page) - 8, 73)
	if rawLoad64(base + page, int(page) - 8) != 73 { ret 4 }
	if coroMemRelease(base, page * 2) != 0 { ret 5 }
	if coroMemRelease(base, page * 2) == 0 { ret 6 }
	heap = coroMemMap(page, true)
	if heap == uint(0) { ret 7 }
	for i = 0; i < 20; i += 1 { rawStore8(heap, i, i + 1) }
	meh_memmove_bytes(heap + 3, heap, 13)
	for i = 0; i < 13; i += 1 { if rawLoad8(heap, i + 3) != i + 1 { ret 8 } }
	meh_memmove_bytes(heap, heap + 3, 13)
	for i = 0; i < 13; i += 1 { if rawLoad8(heap, i) != i + 1 { ret 9 } }
	meh_memzero_bytes(heap + 1, 11)
	for i = 1; i < 12; i += 1 { if rawLoad8(heap, i) != 0 { ret 10 } }
	if rawLoad8(heap, 0) != 1 or rawLoad8(heap, 12) != 13 { ret 11 }
	if coroMemRelease(heap, page) != 0 { ret 12 }
	ret 73
}
fn main() int64 { ret checkMemory() }
MEH
pure_build "$work/memory" -o "$work/memory.exe"
"$readobj" --coff-imports "$work/memory.exe" > "$work/memory.txt"
grep -Fq 'Symbol: VirtualAlloc' "$work/memory.txt"
grep -Fq 'Symbol: VirtualFree' "$work/memory.txt"
run_windows "$work/memory.exe"

mkdir "$work/crc"
cp "$stdlib/runtime/asm/crc32_windows_x86_64.s" "$work/crc/"
cat > "$work/crc/main.meh" <<'MEH'
@asm windows/amd64 "crc32_windows_x86_64.s"
@asm windows/amd64 "sample.s"
extern fn crcSample() uint64
extern fn meh_crc32_ieee_available_native() int64
extern fn meh_crc32_ieee_native(data:uint64, length:int64) int64
extern fn meh_crc32_ieee_update_native(data:uint64, length:int64, crc:int64) int64

fn main() int64
{
	data = crcSample()
	if meh_crc32_ieee_available_native() != 1 { ret 1 }
	if meh_crc32_ieee_native(data, 9) != 0xcbf43926 { ret 2 }
	if meh_crc32_ieee_native(0, 9) != 0 or meh_crc32_ieee_native(data, -1) != 0 { ret 3 }
	crc = meh_crc32_ieee_update_native(data, 4, 0xffffffff)
	crc = meh_crc32_ieee_update_native(data + 4, 5, crc)
	if crc != 0x340bc6d9 or meh_crc32_ieee_update_native(data, 0, crc) != crc { ret 4 }
	ret 73
}
MEH
cat > "$work/crc/sample.s" <<'ASM'
.text
.globl crcSample
crcSample:
	leaq crc_sample(%rip), %rax
	retq
.section .rdata,"dr"
crc_sample:
	.ascii "123456789"
ASM
pure_build "$work/crc" -o "$work/crc.exe"
run_windows "$work/crc.exe"

mkdir "$work/startup"
cp "$stdlib/runtime/coro_memory_windows_x86_64.meh" "$work/startup/"
cp "$stdlib/runtime/windows_unicode_windows_x86_64.meh" "$work/startup/"
# The fixture selects just the native providers, outside the full runtime's
# trusted source directory. Mark the copied raw operations accordingly.
sed 's/^fn /@unsafe fn /' "$stdlib/runtime/startup_windows_x86_64.meh" > "$work/startup/vectors_windows_x86_64.meh"
cat > "$work/startup/main.meh" <<'MEH'
@mod runtime
mut argc:int64 = 0
mut argv:uint64 = 0
mut envp:uint64 = 0
fn runtimeSetArgs(count:int64, values:uint64) { argc = count; argv = values }
fn runtimeSetEnvironment(values:uint64) { envp = values }

@unsafe fn main() int64
{
	if runtimeWindowsInit() != 0 { ret 1 }
	if argc != 3 or rawLoadU64(argv, 24) != uint(0) { ret 2 }
	word = rawLoadU64(argv, 8)
	// UTF-8 bytes of “naïve 雪”, followed by a zero byte.
	if rawLoadU64(word, 0) != uint(0xe9206576afc3616e) or rawLoad16(word, 8) != 0xaa9b { ret 3 }
	if rawLoad8(word, 10) != 0 or rawLoad8(rawLoadU64(argv, 16), 0) != 0 { ret 4 }
	for slot = envp; rawLoadU64(slot, 0) != uint(0); slot += 8
	{
		entry = rawLoadU64(slot, 0)
		// Little-endian “MEH_ARG=”, then the UTF-8 bytes of “été”.
		if rawLoadU64(entry, 0) != uint(0x3d4752415f48454d) { continue }
		if rawLoad32(entry, 8) != 0xc374a9c3 or rawLoad16(entry, 12) != 0x00a9 { ret 5 }
		ret 73
	}
	ret 6
}
MEH
pure_build "$work/startup" -o "$work/startup.exe"
"$readobj" --coff-imports "$work/startup.exe" > "$work/startup.txt"
grep -Fq 'Symbol: CommandLineToArgvW' "$work/startup.txt"
grep -Fq 'Symbol: WideCharToMultiByte' "$work/startup.txt"
MEH_ARG='été' run_windows "$work/startup.exe" 'naïve 雪' ''

mkdir -p "$work/output/asm"
cp "$stdlib/runtime/console_output_windows_x86_64.meh" "$work/output/"
cp "$stdlib/runtime/asm/console_output_windows_x86_64.s" "$work/output/asm/"
cat > "$work/output/main.meh" <<'MEH'
@mod runtime
@asm windows/amd64 "text.s"
extern fn sample() uint64

fn main() int64
{
	if runtimeWriteRaw(3, sample(), 11) >= 0 or runtimeWriteRaw(1, 0, 1) >= 0 { ret 1 }
	if runtimeWriteRaw(1, sample(), 11) != 11 or runtimeWriteRaw(2, sample(), 11) != 11 { ret 2 }
	runtimePlatformExit(73)
	ret 3
}
MEH
cat > "$work/output/text.s" <<'ASM'
.text
.globl sample
sample:
	leaq output_text(%rip), %rax
	retq
.section .rdata,"dr"
output_text:
	.byte 110, 97, 195, 175, 118, 101, 32, 233, 155, 170, 10
ASM
pure_build "$work/output" -o "$work/output.exe"
"$readobj" --coff-imports --unwind "$work/output.exe" > "$work/output.txt"
grep -Fq 'Symbol: WriteConsoleW' "$work/output.txt"
grep -Fq 'Symbol: WriteFile' "$work/output.txt"
grep -Fq 'ALLOC_LARGE size=1128' "$work/output.txt"
if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
	run_windows "$work/output.exe" > "$work/stdout" 2> "$work/stderr"
	printf 'naïve 雪\n' > "$work/expected-output"
	cmp "$work/expected-output" "$work/stdout"
	cmp "$work/expected-output" "$work/stderr"
fi

mkdir -p "$work/budget/asm"
cp "$root/mehc/build_headroom_windows_x86_64.meh" "$work/budget/"
cp "$root/mehc/asm/host_capacity_windows_x86_64.s" "$work/budget/asm/"
cat > "$work/budget/main.meh" <<'MEH'
@mod mehc

fn main() int64
{
	if hostMemoryHeadroomBytes() <= 0 { ret 1 }
	ret 73
}
MEH
pure_build "$work/budget" -o "$work/budget.exe"
"$readobj" --coff-imports --unwind "$work/budget.exe" > "$work/budget.txt"
grep -Fq 'Symbol: GlobalMemoryStatusEx' "$work/budget.txt"
run_windows "$work/budget.exe"

mkdir "$work/host-path"
cp "$stdlib/runtime/windows_unicode_windows_x86_64.meh" "$stdlib/runtime/host_path_queries_windows_x86_64.meh" \
	"$stdlib/runtime/coro_memory_windows_x86_64.meh" "$work/host-path/"
cat > "$work/host-path/main.meh" <<'MEH'
@mod runtime

@unsafe fn main() int64
{
	wide = coroMemMap(2048, true)
	encoded = coroMemMap(4096, true)
	if wide == uint64(0) or encoded == uint64(0) { ret 1 }
	if windowsQueryHostPath(true, wide, 2) != 2 { ret 2 }
	count = windowsQueryHostPath(true, wide, 1024)
	if count <= 12 or count >= 1024 { ret 3 }
	written = windowsPathUTF8(wide, int32(count), encoded, 4096)
	if written <= 12 { ret 4 }
	end = int64(written)
	if rawLoadU64(encoded, end - 12) != uint64(0xaa9be92068a8c36d) or rawLoad32(encoded, end - 4) != 0x6578652e
	{ ret 5 }
	count = windowsQueryHostPath(false, wide, 1024)
	if count < 3 or count >= 1024 or windowsPathUTF8(wide, int32(count), encoded, 4096) <= 0 { ret 6 }
	_ = coroMemRelease(wide, 2048)
	_ = coroMemRelease(encoded, 4096)
	ret 73
}
MEH
pure_build "$work/host-path" -o "$work/mèh 雪.exe"
"$readobj" --coff-imports "$work/mèh 雪.exe" > "$work/host-path.txt"
grep -Fq 'Symbol: GetModuleFileNameW' "$work/host-path.txt"
grep -Fq 'Symbol: GetCurrentDirectoryW' "$work/host-path.txt"
run_windows "$work/mèh 雪.exe"

mkdir -p "$work/file-metadata/asm"
printf 'source file\n' > "$work/file-metadata/mèh 雪.txt"
sed 's/^fn /@unsafe fn /' "$stdlib/runtime/windows_file_native_windows_x86_64.meh" > "$work/file-metadata/files.meh"
cp "$stdlib/runtime/coro_memory_windows_x86_64.meh" "$work/file-metadata/"
sed -e 's/^fn /@unsafe fn /' -e 's/rawAlloc(/fixtureDescriptorAlloc(/g' -e 's/rawFree(/fixtureDescriptorFree(/g' \
	"$stdlib/runtime/windows_descriptor_windows_x86_64.meh" > "$work/file-metadata/windows_descriptor_windows_x86_64.meh"
sed -e 's/^fn /@unsafe fn /' -e 's/rawAlloc(/fixtureDescriptorAlloc(/g' -e 's/rawFree(/fixtureDescriptorFree(/g' \
	"$stdlib/runtime/windows_console_input_windows_x86_64.meh" > "$work/file-metadata/windows_console_input_windows_x86_64.meh"
cp "$stdlib/runtime/windows_file_io_windows_x86_64.meh" "$stdlib/runtime/console_output_windows_x86_64.meh" \
	"$stdlib/runtime/scheduler_sync_windows_x86_64.meh" "$work/file-metadata/"
sed 's/^fn /@unsafe fn /' "$stdlib/runtime/windows_descriptor_control_windows_x86_64.meh" \
	> "$work/file-metadata/windows_descriptor_control_windows_x86_64.meh"
sed 's/^fn /@unsafe fn /' "$stdlib/runtime/windows_process_launch_windows_x86_64.meh" \
	> "$work/file-metadata/windows_process_launch_windows_x86_64.meh"
sed 's/^fn /@unsafe fn /' "$stdlib/runtime/windows_process_command_windows_x86_64.meh" \
	> "$work/file-metadata/windows_process_command_windows_x86_64.meh"
sed -e 's/^fn /@unsafe fn /' -e 's/rawAlloc(/fixtureDescriptorAlloc(/g' -e 's/rawFree(/fixtureDescriptorFree(/g' \
	"$stdlib/runtime/windows_process_child_windows_x86_64.meh" > "$work/file-metadata/windows_process_child_windows_x86_64.meh"
for provider in windows_process_spawn windows_process_pipes windows_process_environment windows_inherited_descriptors windows_process_job; do
	sed 's/^fn /@unsafe fn /' "$stdlib/runtime/${provider}_windows_x86_64.meh" > "$work/file-metadata/${provider}_windows_x86_64.meh"
done
for provider in windows_host_info windows_console_state windows_winsock windows_process_control windows_descriptor_poll windows_file_links windows_console_signal; do
	sed 's/^fn /@unsafe fn /' "$stdlib/runtime/${provider}_windows_x86_64.meh" > "$work/file-metadata/${provider}_windows_x86_64.meh"
done
sed -e 's/^fn /@unsafe fn /' -e 's/rawAlloc(/fixtureDescriptorAlloc(/g' -e 's/rawFree(/fixtureDescriptorFree(/g' \
	"$stdlib/runtime/net_platform_windows_x86_64.meh" > "$work/file-metadata/net_platform_windows_x86_64.meh"
cp "$stdlib/runtime/host_path_queries_windows_x86_64.meh" "$stdlib/runtime/windows_unicode_windows_x86_64.meh" "$work/file-metadata/"
cp "$root/tests/toolchain/fixtures/windows_host_info.meh" "$work/file-metadata/"
cp "$root/tests/toolchain/fixtures/windows_socket.meh" "$stdlib/runtime/net_layout_windows_x86_64.meh" "$work/file-metadata/"
cp "$root/tests/toolchain/fixtures/windows_links.meh" "$work/file-metadata/"
cp "$root/tests/toolchain/fixtures/windows_console_signal.meh" "$work/file-metadata/"
cp "$stdlib/runtime/process_memory_windows_x86_64.meh" "$work/file-metadata/"
{
	printf '@mod runtime\n'
	sed -n '/^const ProcessPoll/p' "$stdlib/runtime/process_run_capture.meh"
} > "$work/file-metadata/process_poll_constants.meh"
sed '/^fn processCaptureAbort(/,$d' "$stdlib/runtime/process_windows_x86_64.meh" > "$work/file-metadata/process_wait.meh"
cp "$stdlib/runtime/syscall_time_windows_x86_64.meh" "$stdlib/runtime/trace_clock.meh" "$work/file-metadata/"
sed 's/^fn /@unsafe fn /' "$stdlib/runtime/windows_path_mutation_windows_x86_64.meh" > "$work/file-metadata/windows_path_mutation_windows_x86_64.meh"
cp "$stdlib/runtime/asm/windows_descriptor_x86_64.s" "$stdlib/runtime/asm/windows_file_io_x86_64.s" \
	"$stdlib/runtime/asm/console_output_windows_x86_64.s" "$stdlib/runtime/asm/scheduler_sync_windows_x86_64.s" \
	"$stdlib/runtime/asm/windows_child_x86_64.s" "$stdlib/runtime/asm/time_windows_x86_64.s" \
	"$stdlib/runtime/asm/windows_console_signal_x86_64.s" \
	"$stdlib/runtime/asm/windows_winsock_x86_64.s" "$stdlib/runtime/asm/process_memory_windows_x86_64.s" \
	"$work/file-metadata/asm/"
cat > "$work/file-metadata/path.s" <<'ASM'
.text
.globl path_bytes
path_bytes:
	leaq sample_path(%rip), %rax
	retq
.globl child_path
child_path:
	leaq sample_child(%rip), %rax
	retq
.section .rdata,"dr"
sample_path:
	.byte 109, 195, 168, 104, 32, 233, 155, 170, 46, 116, 120, 116, 0
sample_child:
	.asciz "child.exe"
ASM
cp "$root/tests/toolchain/fixtures/windows_process/launch-args.s" "$work/file-metadata/"
cp "$root/tests/toolchain/fixtures/windows_process/parent.meh" "$work/file-metadata/launch-parent.meh"
cat > "$work/file-metadata/main.meh" <<'MEH'
@mod runtime
@asm windows/amd64 "path.s"
extern fn path_bytes() uint64
extern fn GetFullPathNameW(path:uint64, capacity:uint32, buffer:uint64, filePart:uint64) uint32
fn trapWrite(message:string) {}
fn runtimeAbort() { runtimePlatformExit(134) }
fn fixtureDescriptorAlloc(size:uint64) uint64 { ret coroMemMap(size, true) }
fn fixtureDescriptorFree(address:uint64) { _ = coroMemRelease(address, windowsDescriptorBytes) }

@unsafe fn checkDescriptor(path:uint64, bytesAddress:uint64) int64
{
	access = windowsGenericRead | windowsGenericWrite
	fd = windowsDescriptorOpenWide(path, access, WindowsFileOpenExisting, windowsNormalFile)
	if fd < 3 { ret 41 }
	if windowsDescriptorOpenWide(path, access, windowsCreateNew, windowsNormalFile) != -17 { ret 42 }
	if windowsDescriptorRead(fd, bytesAddress, 12) != 12 or rawLoad8(bytesAddress, 0) != 115 { ret 43 }
	if windowsDescriptorRead(fd, bytesAddress, 1) != 0 or windowsDescriptorSeek(fd, 0, 0) != 0 { ret 44 }
	old = windowsDescriptorAcquire(fd)
	if old == uint64(0) or windowsDescriptorClose(fd) != 0 { ret 45 }
	if windowsDescriptorRead(fd, bytesAddress, 1) != -9 { ret 46 }
	appendFd = windowsDescriptorOpenWide(path, windowsGenericRead | windowsAppendAccess, windowsOpenAlways, windowsNormalFile)
	if appendFd != fd { ret 47 }
	if meh_windows_read_file(windowsDescriptorHandle(old), bytesAddress, 1) != 1 or
		rawLoad8(bytesAddress, 0) != 115 { ret 48 }
	if windowsDescriptorRelease(old) != 0 { ret 49 }
	if windowsDescriptorSeek(appendFd, 0, 0) != 0 { ret 50 }
	rawStore8(bytesAddress, 0, 33)
	if windowsDescriptorWrite(appendFd, bytesAddress, 1) != 1 { ret 51 }
	if windowsDescriptorFlush(appendFd) != 0 or windowsDescriptorClose(appendFd) != 0 { ret 52 }
	fd = windowsDescriptorOpenWide(path, windowsGenericRead, WindowsFileOpenExisting, windowsNormalFile)
	if fd < 3 or windowsDescriptorSeek(fd, -1, 2) != 12 { ret 53 }
	if windowsDescriptorRead(fd, bytesAddress, 1) != 1 or rawLoad8(bytesAddress, 0) != 33 { ret 54 }
	if windowsDescriptorClose(fd) != 0 or windowsDescriptorClose(fd) != -9 { ret 55 }
	ret 0
}

@unsafe fn checkMutation(path:uint64, scratch:uint64) int64
{
	source = scratch
	data = scratch + 16
	rawStore8(source, 0, 120) // x
	if windowsPathRenameWide(source, path) == 0 { ret 61 }
	before = windowsDescriptorOpenWide(path, windowsGenericRead, WindowsFileOpenExisting, windowsNormalFile)
	if before < 3 or windowsDescriptorRead(before, data, 13) != 13 or windowsDescriptorClose(before) != 0 { ret 62 }
	if rawLoadU64(data, 0) != uint64(0x6620656372756f73) or rawLoad32(data, 8) != 0x0a656c69 or
		rawLoad8(data, 12) != 33 { ret 77 }
	fd = windowsDescriptorOpenWide(source, windowsGenericWrite, windowsCreateNew, windowsNormalFile)
	if fd < 3 { ret 63 }
	rawStore8(data, 0, 42)
	if windowsDescriptorWrite(fd, data, 1) != 1 or windowsDescriptorFlush(fd) != 0 or windowsDescriptorClose(fd) != 0 { ret 64 }
	access = windowsGenericRead | windowsAppendAccess
	firstLock = windowsDescriptorOpenWide(source, access, windowsOpenAlways, windowsNormalFile)
	secondLock = windowsDescriptorOpenWide(source, access, windowsOpenAlways, windowsNormalFile)
	if firstLock < 3 or secondLock < 3 { ret 74 }
	if windowsDescriptorLockCacheFile(firstLock, true) != 0 or windowsDescriptorLockCacheFile(secondLock, false) >= 0 { ret 75 }
	if windowsDescriptorClose(firstLock) != 0 or windowsDescriptorLockCacheFile(secondLock, false) != 0 or
		windowsDescriptorClose(secondLock) != 0 { ret 76 }
	if windowsPathRenameWide(source, path) != 0 or GetFileAttributesW(source) != uint32(0xffffffff) { ret 65 }
	fd = windowsDescriptorOpenWide(path, windowsGenericRead, WindowsFileOpenExisting, windowsNormalFile)
	if fd < 3 or windowsDescriptorRead(fd, data, 8) != 1 or rawLoad8(data, 0) != 42 or windowsDescriptorClose(fd) != 0 { ret 66 }
	if windowsPathChmodWide(path, 0o444) != 0 or (GetFileAttributesW(path) & WindowsFileReadOnly) == 0 { ret 67 }
	if windowsPathChmodWide(path, 0o644) != 0 or (GetFileAttributesW(path) & WindowsFileReadOnly) != 0 { ret 68 }
	rawStore8(source, 0, 100) // d
	if CreateDirectoryW(source, 0) == 0 or SetCurrentDirectoryW(source) == 0 { ret 69 }
	rawStore8(source, 0, 46)
	count = GetFullPathNameW(source, 512, data, 0)
	if count < 3 or count >= 512 or rawLoad16(data, 2 * int64(count - 1)) != 100 { ret 70 }
	rawStore8(source, 2, 46)
	if SetCurrentDirectoryW(source) == 0 { ret 71 }
	rawStore8(source, 0, 100)
	rawStore8(source, 2, 0)
	if RemoveDirectoryW(source) == 0 or windowsPathRemoveWide(path) != 0 { ret 72 }
	ret 0
}

@unsafe fn checkDuplication(path:uint64, data:uint64) int64
{
	fd = windowsDescriptorOpenWide(path, windowsGenericRead, WindowsFileOpenExisting, windowsNormalFile)
	if fd < 3 { ret 80 }
	copyFd = windowsDescriptorDuplicate(fd, 40)
	if copyFd < 40 or windowsDescriptorCloseExec(copyFd, false, false) != 1 { ret 81 }
	if windowsDescriptorCloseExec(fd, true, false) < 0 or windowsDescriptorCloseExec(copyFd, false, false) != 1 { ret 82 }
	if windowsDescriptorRead(fd, data, 1) != 1 or windowsDescriptorSeek(copyFd, 0, 1) != 1 { ret 83 }
	displacedFd = windowsDescriptorOpenWide(path, windowsGenericRead, WindowsFileOpenExisting, windowsNormalFile)
	displaced = windowsDescriptorAcquire(displacedFd)
	if displaced == uint64(0) or windowsDescriptorDuplicateTo(fd, displacedFd) != 0 { ret 84 }
	if windowsDescriptorCloseExec(displacedFd, false, false) != 0 or windowsDescriptorSeek(displacedFd, 0, 1) != 1 { ret 85 }
	if meh_windows_read_file(windowsDescriptorHandle(displaced), data, 1) != 1 or rawLoad8(data, 0) != 115 { ret 86 }
	if windowsDescriptorRelease(displaced) != 0 or windowsDescriptorDuplicateTo(-1, displacedFd) >= 0 { ret 87 }
	if windowsDescriptorDuplicateTo(copyFd, copyFd) != 0 or windowsDescriptorCloseExec(copyFd, false, false) != 0 { ret 88 }
	if windowsDescriptorClose(fd) != 0 or windowsDescriptorClose(copyFd) != 0 or windowsDescriptorClose(displacedFd) != 0 { ret 89 }
	ret 0
}

@unsafe fn checkPipe(scratch:uint64) int64
{
	if windowsDescriptorCreatePipe(scratch) != 0 { ret 90 }
	reader = rawLoad64(scratch, 0)
	writer = rawLoad64(scratch, 8)
	data = scratch + 32
	if windowsDescriptorCloseExec(reader, false, false) != 1 or windowsDescriptorCloseExec(writer, false, false) != 1 { ret 91 }
	if windowsDescriptorNonBlockingMode(reader, false, false) != 0 { ret 92 }
	copyReader = windowsDescriptorDuplicate(reader, 81)
	if copyReader < 81 { ret 130 }
	if windowsDescriptorNonBlockingMode(reader, true, true) < 0 { ret 131 }
	if (windowsDescriptorNonBlockingMode(copyReader, false, false) & 1) != 1 { ret 132 }
	if windowsDescriptorRead(copyReader, data, 1) != -11 { ret 133 }
	if windowsDescriptorNonBlockingMode(copyReader, true, false) < 0 or windowsDescriptorNonBlockingMode(reader, false, false) != 0 { ret 134 }
	if windowsDescriptorClose(copyReader) != 0 { ret 135 }
	saved = windowsDescriptorDuplicate(1, 80)
	if saved < 80 or windowsDescriptorDuplicateTo(writer, 1) != 0 { ret 93 }
	if windowsDescriptorClose(writer) != 0 { ret 94 }
	rawStore8(data, 0, 93)
	if runtimeWriteRaw(1, data, 1) != 1 { ret 95 }
	if windowsDescriptorDuplicateTo(saved, 1) != 0 or windowsDescriptorClose(saved) != 0 { ret 96 }
	if windowsDescriptorNonBlockingMode(reader, true, true) < 0 { ret 136 }
	rawStore8(data, 0, 0)
	if windowsDescriptorRead(reader, data, 1) != 1 or rawLoad8(data, 0) != 93 { ret 97 }
	if windowsDescriptorRead(reader, data, 1) != 0 or windowsDescriptorClose(reader) != 0 { ret 98 }
	ret 0
}

@unsafe fn main() int64
{
	page = coroMemMap(4096, true)
	if page == uint64(0) { ret 1 }
	wide = page + 32
	info = page + 128
	source = path_bytes()
	if windowsFileWidePath(source, 13, 0, 0) != 0 { ret 2 }
	rawStore8(page, 0, 255)
	if windowsFileWidePath(page, 1, 0, 0) != 0 { ret 3 }
	count = windowsFileWidePath(source, 12, 0, 0)
	if count != 10 or windowsFileWidePath(source, 12, wide, int32(count - 1)) != 0 { ret 4 }
	if windowsFileWidePath(source, 12, wide, count) != count or rawLoad16(wide, 18) != 0 { ret 5 }
	handle = windowsFileOpenAttributes(wide, true)
	if handle == WindowsInvalidFileHandle { ret 6 }
	if windowsFileReadMetadata(handle, info, true) != 0 { ret 7 }
	if rawLoad32(info, 32) != 0 or rawLoad32(info, 36) != 12 or rawLoad32(info, 40) < 1 { ret 8 }
	if rawLoad64(info + WindowsFileBasicOffset, 16) <= 116444736000000000 { ret 9 }
	if CloseHandle(handle) == 0 { ret 10 }
	handle = windowsFileOpenAttributes(wide, false)
	if handle == WindowsInvalidFileHandle { ret 14 }
	identity = page + 1024
	second = identity + 64
	idError = windowsFileReadIdentity(handle, identity)
	if CloseHandle(handle) == 0 or idError != 0 { ret 15 }
	handle = windowsFileOpenAttributes(wide, true)
	if handle == WindowsInvalidFileHandle { ret 16 }
	otherError = windowsFileReadIdentity(handle, second)
	if CloseHandle(handle) == 0 or otherError != 0 { ret 17 }
	for offset = 0; offset < 32; offset += 8
	{
		if rawLoad64(identity, offset) != rawLoad64(second, offset) { ret 18 }
	}
	descriptorStatus = checkDescriptor(wide, page + 2048)
	if descriptorStatus != 0 { ret descriptorStatus }
	aliasStatus = checkDuplication(wide, page + 2048)
	if aliasStatus != 0 { ret aliasStatus }
	pipeStatus = checkPipe(page + 2112)
	if pipeStatus != 0 { ret pipeStatus }
	rawStore8(wide, 0, 46)
	rawStore8(wide, 1, 0)
	rawStore8(wide, 2, 0)
	rawStore8(wide, 3, 0)
	directoryFd = windowsDescriptorOpenWide(wide, windowsGenericRead, WindowsFileOpenExisting, windowsNormalFile)
	if directoryFd < 3 { ret 56 }
	directory = windowsDescriptorAcquire(directoryFd)
	if directory == uint64(0) { ret 57 }
	if windowsFileReadMetadata(windowsDescriptorHandle(directory), info, true) != 0 or
		(uint32(rawLoad32(info, 0)) & WindowsFileDirectory) == 0 { ret 58 }
	if windowsDescriptorRelease(directory) != 0 or windowsDescriptorClose(directoryFd) != 0 { ret 59 }
	rawStore8(wide, 0, 42)
	rawStore8(wide, 1, 0)
	rawStore8(wide, 2, 0)
	rawStore8(wide, 3, 0)
	find = FindFirstFileW(wide, info)
	if find == WindowsInvalidFileHandle { ret 11 }
	found = false
	for
	{
		if rawLoad16(info, 44) == 109 and rawLoad16(info, 46) == 232 and rawLoad16(info, 52) == 0x96ea
		{ found = true }
		if FindNextFileW(find, info) == 0 { break }
	}
	code = GetLastError()
	if FindClose(find) == 0 or !found or code != WindowsNoMoreFiles { ret 12 }
	if windowsFileWidePath(source, 12, wide, count) != count { ret 19 }
	linkStatus = checkWindowsLinks(wide)
	if linkStatus != 0 { ret linkStatus }
	mutationStatus = checkMutation(wide, page + 2304)
	if mutationStatus != 0 { ret mutationStatus }
	launchStatus = checkLaunch(page + 3072)
	if launchStatus != 0 { ret launchStatus }
	if !checkWindowsHostInfo(page) { ret 101 }
	if !checkWindowsLoopback(page, NetAfInet) { ret 102 }
	if !checkWindowsLoopback(page, NetAfInet6) { ret 103 }
	if !checkWindowsDatagram(page) { ret 104 }
	pollStatus = checkWindowsPipePoll(page)
	if pollStatus != 0 { ret pollStatus }
	if !checkWindowsConsoleSignal() { ret 126 }
	originalMask = windowsSwapFileMask(0o222)
	if windowsCreateFileAttributes(0o666) != WindowsFileReadOnly or windowsSwapFileMask(originalMask) != 0o222 or
		windowsCreateFileAttributes(0o666) != windowsNormalFile { ret 127 }
	if coroMemRelease(page, 4096) != 0 { ret 13 }
	ret 73
}
MEH
mkdir -p "$work/launch-child"
cp "$work/file-metadata/launch-args.s" "$work/launch-child/"
cp "$root/tests/toolchain/fixtures/windows_process/child.meh" "$work/launch-child/main.meh"
pure_build "$work/launch-child" -o "$work/file-metadata/child.exe"
pure_build "$work/file-metadata" -o "$work/file-metadata.exe"
"$readobj" --coff-imports "$work/file-metadata.exe" > "$work/file-metadata.txt"
grep -Fq 'Symbol: CreateFileW' "$work/file-metadata.txt"
grep -Fq 'Symbol: GetFileInformationByHandle' "$work/file-metadata.txt"
grep -Fq 'Symbol: FindFirstFileW' "$work/file-metadata.txt"
grep -Fq 'Symbol: SetFilePointerEx' "$work/file-metadata.txt"
grep -Fq 'Symbol: MoveFileExW' "$work/file-metadata.txt"
grep -Fq 'Symbol: LockFileEx' "$work/file-metadata.txt"
grep -Fq 'Symbol: CreatePipe' "$work/file-metadata.txt"
grep -Fq 'Symbol: DuplicateHandle' "$work/file-metadata.txt"
grep -Fq 'Symbol: CreateProcessW' "$work/file-metadata.txt"
grep -Fq 'Symbol: UpdateProcThreadAttribute' "$work/file-metadata.txt"
grep -Fq 'Symbol: TerminateProcess' "$work/file-metadata.txt"
grep -Fq 'Symbol: K32GetProcessMemoryInfo' "$work/file-metadata.txt"
grep -Fq 'Symbol: PeekNamedPipe' "$work/file-metadata.txt"
grep -Fq 'Symbol: CompareStringOrdinal' "$work/file-metadata.txt"
grep -Fq 'Symbol: GetComputerNameExW' "$work/file-metadata.txt"
grep -Fq 'Symbol: RtlGetVersion' "$work/file-metadata.txt"
grep -Fq 'Symbol: BCryptGenRandom' "$work/file-metadata.txt"
grep -Fq 'Symbol: SetConsoleMode' "$work/file-metadata.txt"
grep -Fq 'Symbol: WSAStartup' "$work/file-metadata.txt"
grep -Fq 'Symbol: WSASocketW' "$work/file-metadata.txt"
grep -Fq 'Symbol: closesocket' "$work/file-metadata.txt"
grep -Fq 'Symbol: sendto' "$work/file-metadata.txt"
grep -Fq 'Symbol: recvfrom' "$work/file-metadata.txt"
grep -Fq 'Symbol: shutdown' "$work/file-metadata.txt"
grep -Fq 'Symbol: GetCurrentProcessId' "$work/file-metadata.txt"
grep -Fq 'Symbol: Process32FirstW' "$work/file-metadata.txt"
grep -Fq 'Symbol: ProcessIdToSessionId' "$work/file-metadata.txt"
grep -Fq 'Symbol: OpenProcess' "$work/file-metadata.txt"
grep -Fq 'Symbol: WSAPoll' "$work/file-metadata.txt"
grep -Fq 'Symbol: ioctlsocket' "$work/file-metadata.txt"
grep -Fq 'Symbol: NtQueryInformationFile' "$work/file-metadata.txt"
grep -Fq 'Symbol: CreateSymbolicLinkW' "$work/file-metadata.txt"
grep -Fq 'Symbol: DeviceIoControl' "$work/file-metadata.txt"
grep -Fq 'Symbol: GetTempPathW' "$work/file-metadata.txt"
grep -Fq 'Symbol: SetConsoleCtrlHandler' "$work/file-metadata.txt"
(cd "$work/file-metadata" && run_windows "$work/file-metadata.exe")

mkdir "$work/socket-descriptors"
cp "$root/tests/toolchain/fixtures/windows_socket_descriptors.meh" "$work/socket-descriptors/main.meh"
"$compiler" build "$work/socket-descriptors/main.meh" --stdlib "$stdlib" --target windows/amd64 \
	--runtime full --static-runtime --static-stdlib -o "$work/socket-descriptors/probe.exe"
run_windows "$work/socket-descriptors/probe.exe"

mkdir "$work/environment"
cp "$root/tests/toolchain/fixtures/windows_environment.meh" "$work/environment/main.meh"
"$compiler" build "$work/environment/main.meh" --stdlib "$stdlib" --target windows/amd64 \
	--runtime full --static-runtime --static-stdlib -o "$work/environment/environment.exe"
(cd "$work/environment" && MEH_PARITY_MIXED=initial run_windows "$work/environment/environment.exe")

mkdir "$work/inherited-descriptors"
cp "$root/tests/toolchain/fixtures/windows_process/inherited.meh" "$work/inherited-descriptors/main.meh"
"$compiler" build "$work/inherited-descriptors/main.meh" --stdlib "$stdlib" --target windows/amd64 \
	--runtime full --static-runtime --static-stdlib -o "$work/inherited-descriptors/parent.exe"
if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
	(cd "$work/inherited-descriptors" && run_windows "$work/inherited-descriptors/parent.exe" ./parent.exe)
fi

mkdir "$work/process-group"
cp "$root/tests/toolchain/fixtures/windows_process/group.meh" "$work/process-group/main.meh"
"$compiler" build "$work/process-group/main.meh" --stdlib "$stdlib" --target windows/amd64 \
	--runtime full --static-runtime --static-stdlib -o "$work/process-group/group.exe"
"$readobj" --coff-imports "$work/process-group/group.exe" > "$work/process-group/imports.txt"
grep -Fq 'Symbol: GenerateConsoleCtrlEvent' "$work/process-group/imports.txt"
grep -Fq 'Symbol: AssignProcessToJobObject' "$work/process-group/imports.txt"
grep -Fq 'Symbol: TerminateJobObject' "$work/process-group/imports.txt"
if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
	(cd "$work/process-group" && run_windows "$work/process-group/group.exe" ./group.exe)
	for scenario in tree orphan; do
		(cd "$work/process-group" && run_windows "$work/process-group/group.exe" ./group.exe "$scenario")
	done
	if [ -t 0 ] && [ -t 1 ]; then
		(cd "$work/process-group" && run_windows "$work/process-group/group.exe" ./group.exe signal)
	fi
fi

mkdir "$work/process-session"
cp "$root/tests/toolchain/fixtures/windows_process/session.meh" "$work/process-session/main.meh"
"$compiler" build "$work/process-session/main.meh" --stdlib "$stdlib" --target windows/amd64 \
	--runtime full --static-runtime --static-stdlib -o "$work/process-session/session.exe"
if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
	(cd "$work/process-session" && run_windows "$work/process-session/session.exe" ./session.exe)
	if [ -t 0 ] && [ -t 1 ]; then
		(cd "$work/process-session" && run_windows "$work/process-session/session.exe" ./session.exe console)
	fi
fi

mkdir "$work/filewatcher"
"$compiler" build "$root/tests/toolchain/filewatcher_integration.meh" --stdlib "$stdlib" --target windows/amd64 \
	--runtime full --static-runtime --static-stdlib -o "$work/filewatcher/probe.exe"
"$readobj" --coff-imports "$work/filewatcher/probe.exe" > "$work/filewatcher/imports.txt"
grep -Fq 'Symbol: ReadDirectoryChangesW' "$work/filewatcher/imports.txt"
grep -Fq 'Symbol: GetQueuedCompletionStatus' "$work/filewatcher/imports.txt"
if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
	(cd "$work/filewatcher" && "$WINDOWS_AMD64_RUNNER" "$work/filewatcher/probe.exe")
fi
sh "$root/tests/toolchain/windows_profile_test.sh" "$compiler" "$stdlib" "$work/profiler"

# Exercise the hosted PE link and startup independently of the rest of the
# platform providers. Both native process-vector sources are from the SDK.
mkdir -p "$work/hosted/sdk/runtime/asm" "$work/hosted/sdk/os" "$work/hosted/source"
printf '@mod os\n' > "$work/hosted/sdk/os/os.meh"
cp "$stdlib/runtime/startup_windows_x86_64.meh" "$stdlib/runtime/coro_memory_windows_x86_64.meh" \
	"$stdlib/runtime/windows_unicode_windows_x86_64.meh" \
	"$stdlib/runtime/coro_memory_reserve.meh" \
	"$stdlib/runtime/host_zone_windows_x86_64.meh" \
	"$stdlib/runtime/syscall_time.meh" "$stdlib/runtime/syscall_time_windows_x86_64.meh" "$stdlib/runtime/trace_clock.meh" \
	"$work/hosted/sdk/runtime/"
cp "$stdlib/runtime/asm/time_windows_x86_64.s" "$work/hosted/sdk/runtime/asm/"
cat > "$work/hosted/sdk/runtime/runtime.meh" <<'MEH'
@mod runtime
const runtimeLeakTrackingEnabled:bool = false
mut argCount:int64 = 0
mut envVector:uint64 = 0
extern fn ExitProcess(code:uint32)
fn MehRuntimeABI() int64 { ret 6 }
fn runtimeStartup()
{
	if argCount <= 0 or envVector == uint(0) { ExitProcess(1) }
	reservation = coroMemReserve(4096)
	if reservation == uint(0) or coroMemRelease(reservation, 4096) != 0 { ExitProcess(6) }
}
fn runtimeTelemetryStartup() {}
fn runtimeTelemetryShutdown() {}
fn runtimeSetArgs(count:int64, vector:uint64)
{
	if vector == uint(0) { ExitProcess(2) }
	argCount = count
}
fn runtimeSetEnvironment(vector:uint64) { envVector = vector }
fn WindowsZoneTest() bool
{
	// Fixed 45-minute bias to exercise conversion without changing the
	// host timezone. The transition fields are zero for a fixed offset.
	zone = coroMemMap(172, true)
	if zone == uint(0) { ret false }
	rawStore32(zone, 0, 45)
	offset = meh_windows_local_offset_ticks(116444736000000000, zone)
	_ = coroMemRelease(zone, 172)
	current = runtimeZoneOffset(1700000000)
	ret offset == -27000000000 and runtimeZoneOffset(-11644473601) == 0 and
		runtimeZoneOffset(922337203685) == 0 and current >= -86400 and current <= 86400
}
MEH
{
	printf '@mod runtime\n'
	sed -n '/^fn MehRuntimeAmd64CallbackFrames()/p' "$stdlib/runtime/rc.meh"
} > "$work/hosted/sdk/runtime/stack_contract.meh"
cat > "$work/hosted/source/main.meh" <<'MEH'
@inc runtime
fn main() int64
{
	start = clock()
	wall = nano()
	if start <= 0 or wall < 1577836800000000000 { ret 3 }
	if now() < wall / 1000000000 { ret 4 }
	sleep(40)
	if clock() - start < 10 { ret 5 }
	if !runtime.WindowsZoneTest() { ret 7 }
	ret 73
}
MEH
for mode in auto full; do
	PATH="$work/deny:$PATH" "$compiler" build "$work/hosted/source/main.meh" --stdlib "$work/hosted/sdk" --target windows/amd64 --runtime "$mode" -o "$work/hosted-$mode.exe"
	"$readobj" --coff-imports --unwind "$work/hosted-$mode.exe" > "$work/hosted-$mode.txt"
	grep -Fq 'Symbol: CommandLineToArgvW' "$work/hosted-$mode.txt"
	grep -Fq 'Symbol: QueryPerformanceCounter' "$work/hosted-$mode.txt"
	grep -Fq 'Symbol: GetSystemTimePreciseAsFileTime' "$work/hosted-$mode.txt"
	grep -Fq 'Symbol: GetTimeZoneInformationForYear' "$work/hosted-$mode.txt"
	grep -Fq 'Symbol: SystemTimeToTzSpecificLocalTime' "$work/hosted-$mode.txt"
	grep -Fq 'SET_FPREG' "$work/hosted-$mode.txt"
	run_windows "$work/hosted-$mode.exe"
done

mkdir "$work/hosted-recursive"
cat > "$work/hosted-recursive/main.meh" <<'MEH'
extern fn GetCurrentThreadId() uint32

fn recursiveClock(depth:int64) int64
{
	if depth == 0
	{
		sleep(1)
		if GetCurrentThreadId() == 0 { ret -1 }
		ret 0
	}
	ret recursiveClock(depth - 1) + 1
}

fn main() int64
{
	if recursiveClock(1300) != 1300 { ret 8 }
	ret 73
}
MEH
PATH="$work/deny:$PATH" "$compiler" build "$work/hosted-recursive/main.meh" --stdlib "$work/hosted/sdk" \
	--target windows/amd64 --runtime full -o "$work/hosted-recursive.exe"
"$readobj" --coff-imports --unwind "$work/hosted-recursive.exe" > "$work/hosted-recursive.txt"
grep -Fq 'Symbol: Sleep' "$work/hosted-recursive.txt"
grep -Fq 'Symbol: GetCurrentThreadId' "$work/hosted-recursive.txt"
grep -Fq 'SET_FPREG' "$work/hosted-recursive.txt"
run_windows "$work/hosted-recursive.exe"

mkdir "$work/hosted-string-constant"
cat > "$work/hosted-string-constant/main.meh" <<'MEH'
@inc os
fn background() { sleep(5) }
fn check() int64
{
	sleep(1)
	if os.Separator == "\\" { ret 73 }
	ret 1
}
fn main() int64
{
	task = co background()
	detach(task)
	ret check()
}
MEH
PATH="$work/deny:$PATH" "$compiler" build "$work/hosted-string-constant/main.meh" --stdlib "$stdlib" \
	--target windows/amd64 --runtime full --static-runtime --static-stdlib -o "$work/hosted-string-constant/app.exe"
run_windows "$work/hosted-string-constant/app.exe"

mkdir "$work/shared-runtime"
cat > "$work/shared-runtime/main.meh" <<'MEH'
@inc strings

fn main() int64
{
	args = argv
	if len(args) != 1 { ret 8 }
	text = strings.Join([args[0], "library"], " ")
	if text != "runtime library" { ret 9 }
	if clock() <= 0 { ret 10 }
	ret 73
}
MEH
PATH="$work/deny:$PATH" "$compiler" build "$work/shared-runtime/main.meh" --stdlib "$stdlib" \
	--target windows/amd64 --runtime full --shared-runtime external --static-stdlib -o "$work/shared-runtime/app.exe"
"$readobj" --coff-imports "$work/shared-runtime/app.exe" > "$work/shared-runtime/imports.txt"
grep -Fq 'Name: meh_runtime_full.dll' "$work/shared-runtime/imports.txt"
grep -Fq 'Symbol: mehfn.runtimeStartupArgv' "$work/shared-runtime/imports.txt"
"$readobj" --coff-exports --coff-imports "$work/shared-runtime/meh_runtime_full.dll" > "$work/shared-runtime/runtime.txt"
grep -Fq 'Name: mehfn.MehRuntimeDiagnosticsFull' "$work/shared-runtime/runtime.txt"
grep -Fq 'Symbol: CommandLineToArgvW' "$work/shared-runtime/runtime.txt"
run_windows "$work/shared-runtime/app.exe" runtime

PATH="$work/deny:$PATH" "$compiler" build "$work/shared-runtime/main.meh" --stdlib "$stdlib" \
	--target windows/amd64 --runtime auto --shared-runtime external --static-stdlib -o "$work/shared-runtime/auto.exe"
"$readobj" --coff-imports "$work/shared-runtime/auto.exe" > "$work/shared-runtime/auto-imports.txt"
grep -Fq 'Name: meh_runtime.dll' "$work/shared-runtime/auto-imports.txt"
"$readobj" --coff-imports "$work/shared-runtime/meh_runtime.dll" > "$work/shared-runtime/auto-runtime.txt"
if grep -Eq 'Symbol: (GetThreadContext|GetThreadTimes|Thread32First)' "$work/shared-runtime/auto-runtime.txt"; then exit 1; fi
run_windows "$work/shared-runtime/auto.exe" runtime

cp -R "$root/tests/toolchain/fixtures/windows_console_input" "$work/"
"$compiler" build "$work/windows_console_input/main.meh" --stdlib "$stdlib" \
	--target windows/amd64 --runtime full --static-runtime --static-stdlib --cc "$clang" --sysroot "$work/sdk" \
	-o "$work/windows_console_input/console-input.exe"
"$readobj" --coff-imports "$work/windows_console_input/console-input.exe" | grep -Fq 'Symbol: ReadConsoleW'
run_windows "$work/windows_console_input/console-input.exe"

mkdir "$work/shared-stdlib"
cat > "$work/shared-stdlib/main.meh" <<'MEH'
@inc binary
@inc filewatcher
@inc math
@inc os
@inc strings

fn main() int64
{
	value, found = os.Getenv("MEH_HOSTED_VALUE")
	if !found { ret 1 }
	text = strings.Join([value, "runtime"], " ")
	if text != "shared runtime" { ret 2 }
	if !binary.Equal(strbytes(text), strbytes("shared runtime")) { ret 3 }
	if math.Sqrt(81.0) != 9.0 { ret 4 }
	result, e = os.Run(["cmd.exe", "/d", "/c", "echo", "shared"])
	if e != nil or len(result) != 3 { ret 5 }
	if strings.Trim(result[0]) != "shared" or result[1] != "" or result[2] != "0" { ret 6 }
	watcher, e = filewatcher.New()
	if e != nil or watcher.Close() != nil { ret 7 }
	ret 73
}
MEH
PATH="$work/deny:$PATH" "$compiler" build "$work/shared-stdlib/main.meh" --stdlib "$stdlib" \
	--target windows/amd64 --runtime full --shared-runtime external -o "$work/shared-stdlib/app.exe"
"$readobj" --coff-imports "$work/shared-stdlib/app.exe" > "$work/shared-stdlib/imports.txt"
grep -Fq 'Name: meh_runtime_full.dll' "$work/shared-stdlib/imports.txt"
grep -Fq 'Name: meh_std_full.dll' "$work/shared-stdlib/imports.txt"
grep -Fq 'Symbol: mehfn.math.Sqrt' "$work/shared-stdlib/imports.txt"
grep -Fq 'Symbol: mehfn.os.Getenv' "$work/shared-stdlib/imports.txt"
"$readobj" --coff-imports --coff-exports "$work/shared-stdlib/meh_std_full.dll" > "$work/shared-stdlib/provider.txt"
grep -Fq 'Name: meh_runtime_full.dll' "$work/shared-stdlib/provider.txt"
grep -Fq 'Name: ucrtbase.dll' "$work/shared-stdlib/provider.txt"
grep -Fq 'Name: meh_std.MehStdCheckedAMD64ABI' "$work/shared-stdlib/provider.txt"
MEH_HOSTED_VALUE=shared run_windows "$work/shared-stdlib/app.exe"

PATH="$work/deny:$PATH" "$compiler" build "$root/tests/toolchain/filewatcher_integration.meh" --stdlib "$stdlib" \
	--target windows/amd64 --runtime full --shared-runtime external -o "$work/shared-stdlib/filewatcher.exe"
"$readobj" --coff-imports "$work/shared-stdlib/filewatcher.exe" | grep -Fq 'Symbol: mehfn.filewatcher.New'
if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
	(cd "$work/shared-stdlib" && "$WINDOWS_AMD64_RUNNER" "$work/shared-stdlib/filewatcher.exe")
fi

mkdir "$work/hosted-dll"
cp -R "$root/tests/toolchain/fixtures/amd64_shared_handles/." "$work/hosted-dll/"
sed -e 's@../libtickets\.so@../tickets.dll@' -e 's/ret 42$/ClearBoot(); ret 73/' -e 's/if !dropLocally()/if !checkTuples() or !dropLocally()/' \
	"$work/hosted-dll/app/main.meh" > "$work/hosted-dll/app/windows.meh"
rm "$work/hosted-dll/app/main.meh"
cat >> "$work/hosted-dll/app/windows.meh" <<'MEH'
extern fn Small(value:int64) uint8,bool,int16
extern fn Large(scale:float64, count:int64, extra:float32, last:int64) int64,float64,float32
extern fn BootValue(last:int64) int64
extern fn ClearBoot()
fn checkTuples() bool
{
	small, ok, signed = Small(42)
	count, scale, extra = Large(1.25, 25, 3.5, 17)
	ret small == 43 and ok and signed == -42 and count == 42 and scale == 2.25 and extra == 3.5 and BootValue(1) == 73
}
MEH
cat >> "$work/hosted-dll/provider/tickets.meh" <<'MEH'
fn Flags(value:int64) bool,bool { ret value == 42, value < 0 }
fn Small(value:int64) uint8,bool,int16 { ret uint8(value + 1), value == 42, int16(-value) }
fn Large(scale:float64, count:int64, extra:float32, last:int64) int64,float64,float32 { ret count + last, scale + 1.0, extra }
mut boots:int64
class Boot
{
	seed:int64
	fn init(value:int64) { self.seed=value; boots+=1 }
}
mut boot:Boot = new Boot(71)
fn BootValue(last:int64) int64 { ret boot.seed + boots + last }
fn ClearBoot() { boot=nil }
MEH
hosted_dll_build() {
	"$compiler" build "$@" --stdlib "$stdlib" --target windows/amd64 \
		--runtime full --shared-runtime external --static-stdlib
}
PATH="$work/deny:$PATH" hosted_dll_build "$work/hosted-dll/provider" -o "$work/hosted-dll/tickets.dll"
PATH="$work/deny:$PATH" check_dll_cache "$work/hosted-dll/tickets" hosted_dll_build "$work/hosted-dll/provider"
"$readobj" --coff-imports --coff-exports "$work/hosted-dll/tickets.dll" > "$work/hosted-dll/tickets.txt"
grep -Fq 'Name: meh_runtime_full.dll' "$work/hosted-dll/tickets.txt"
grep -Fq 'Symbol: InitOnceExecuteOnce' "$work/hosted-dll/tickets.txt"
grep -Fq 'Name: tickets.Small' "$work/hosted-dll/tickets.txt"
grep -Fq '.tickets.drop.Ticket' "$work/hosted-dll/tickets.txt"
"$readobj" --file-headers "$work/hosted-dll/tickets.dll" | grep -Fq 'AddressOfEntryPoint: 0x0'
PATH="$work/deny:$PATH" hosted_dll_build "$work/hosted-dll/app/windows.meh" -o "$work/hosted-dll/client.exe"
if ! (export MEH_LEAK=1; run_windows "$work/hosted-dll/client.exe") > "$work/hosted-dll/client.log" 2>&1; then
	cat "$work/hosted-dll/client.log" >&2
	exit 1
fi
if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
	grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$work/hosted-dll/client.log"
fi

PATH="$work/deny:$PATH" hosted_dll_build "$work/hosted-dll/provider" -o "$work/hosted-dll/ticket-provider.dll"
sed 's@../tickets.dll@../ticket-provider.dll@' "$work/hosted-dll/app/windows.meh" > "$work/hosted-dll/app/hyphenated.meh"
PATH="$work/deny:$PATH" hosted_dll_build "$work/hosted-dll/app/hyphenated.meh" -o "$work/hosted-dll/hyphenated-client.exe"
run_windows "$work/hosted-dll/hyphenated-client.exe"

head -n 1 "$work/hosted-dll/app/windows.meh" > "$work/hosted-dll/app/duplicate-runtime.meh"
printf 'fn main() int64 { ret 73 }\n' >> "$work/hosted-dll/app/duplicate-runtime.meh"
if "$compiler" build "$work/hosted-dll/app/duplicate-runtime.meh" --stdlib "$stdlib" --target windows/amd64 --runtime full \
	--static-runtime --static-stdlib -o "$work/hosted-dll/duplicate-runtime.exe" > "$work/hosted-dll/duplicate-runtime.log" 2>&1; then
	printf 'Hosted Windows build accepted multiple runtime owners\n' >&2
	exit 1
fi
grep -Fq 'cannot prove a single runtime owner' "$work/hosted-dll/duplicate-runtime.log"

mkdir "$work/hosted-dll/suspending"
cp "$work/hosted-dll/provider/mehkfile" "$work/hosted-dll/suspending/"
sed 's/fn init(value:int64) { self.seed=value; boots+=1 }/fn init(value:int64) { sleep(1); self.seed=value; boots+=1 }/' \
	"$work/hosted-dll/provider/tickets.meh" > "$work/hosted-dll/suspending/tickets.meh"
if hosted_dll_build "$work/hosted-dll/suspending" -o "$work/hosted-dll/suspending.dll" > "$work/hosted-dll/suspending.log" 2>&1; then
	printf 'Hosted Windows DLL accepted a suspending global initialiser\n' >&2
	exit 1
fi
grep -Fq 'global initialisers must complete synchronously' "$work/hosted-dll/suspending.log"

mkdir "$work/hosted-dll/caller"
cp "$work/hosted-dll/tickets.h" "$work/hosted-dll/tickets.lib" "$work/hosted-dll/caller/"
cp "$root/tests/toolchain/fixtures/windows_hosted_dll/caller.c" "$work/hosted-dll/caller/check.c"
cat > "$work/hosted-dll/caller/main.meh" <<'MEH'
@link windows tickets
@impl c check_dll "check.c"
extern fn check_dll() int64
fn main() int64 { ret check_dll() }
MEH
build "$work/hosted-dll/caller/main.meh" --cc "$clang" --sysroot "$work/sdk" -o "$work/hosted-dll/c-caller.exe"
"$readobj" --coff-imports "$work/hosted-dll/c-caller.exe" > "$work/hosted-dll/c-caller.txt"
grep -Fq 'Name: tickets.dll' "$work/hosted-dll/c-caller.txt"
if grep -Fq 'Name: meh_runtime' "$work/hosted-dll/c-caller.txt"; then
	printf 'C host should load the Meh runtime through the DLL\n' >&2
	exit 1
fi
run_windows "$work/hosted-dll/c-caller.exe"

mkdir "$work/callbacks"
cp "$root/tests/toolchain/fixtures/windows_callbacks/driver.c" "$work/callbacks/"
cp "$root/tests/toolchain/fixtures/windows_record_export/provider.meh" "$work/callbacks/main.meh"
cat >> "$work/callbacks/main.meh" <<'MEH'
@impl c drive_callbacks "driver.c"
extern fn drive_callbacks(seed:int64, gain:fn(Real) Real, rotate:fn(Odd) Odd,
	rescale:fn(Mixed,float64,int32) Mixed, adjust:fn(int64,float64,int64,int64,int64,int64,Large,int64) Large) int64
extern fn drive_record(value:Mixed, rescale:fn(Mixed,float64,int32) Mixed) Mixed
fn Rescale(value:Mixed, delta:float64, adjustment:int32) Mixed
{
	ret new Mixed{count:value.count + int64(adjustment), scale:value.scale + delta}
}
fn invokeCallbacks(value:Mixed) int64
{
	mixed = drive_record(value, Rescale)
	if mixed.count != 4 or mixed.scale != 3.75 { ret 6 }
	ret drive_callbacks(5, Gain, Rotate, Rescale, Extend)
}
fn main() int64
{
	value = Rescale(new Mixed{count:5, scale:1.25}, 0.0, 0)
	ret invokeCallbacks(value)
}
MEH
for mode in none full; do
	"$compiler" build "$work/callbacks/main.meh" --stdlib "$stdlib" --target windows/amd64 \
		--runtime "$mode" --cc "$clang" --sysroot "$work/sdk" -o "$work/callbacks-$mode.exe"
	run_windows "$work/callbacks-$mode.exe"
done
cat > "$work/callbacks/closure.meh" <<'MEH'
extern fn invoke(callback:fn(int64) int64) int64
fn main() int64
{
	seed:int64 = 3
	ret invoke(fn(value:int64) int64 { ret value + seed })
}
MEH
if "$compiler" build "$work/callbacks/closure.meh" --stdlib "$stdlib" --target windows/amd64 \
	--runtime full -o "$work/callbacks-closure.exe" > "$work/callbacks/closure.log" 2>&1; then
	printf 'Win64 foreign call accepted a capturing callback\n' >&2
	exit 1
fi
grep -Fq 'Win64 C callback requires a named Meh function' "$work/callbacks/closure.log"

mkdir "$work/assembler"
cat > "$work/assembler/main.meh" <<'MEH'
@inc nativeasm
@inc os

fn main() int64
{
	data, failure = nativeasm.AssembleARM64("fixture.s", ".text\n.globl fixture\nfixture:\nret\n", false, 0)
	if failure != nil or len(data) == 0 { ret 1 }
	directory, failure = os.Realpath(".")
	if failure != nil or !os.IsAbs(directory) or !os.Isdir(directory) { ret 2 }
	same, failure = os.Realpath(os.ToSlash(directory))
	if failure != nil or same != directory { ret 3 }
	ret 73
}
MEH
PATH="$work/deny:$PATH" "$compiler" build "$work/assembler/main.meh" --stdlib "$stdlib" \
	--target windows/amd64 --runtime full --static-runtime --static-stdlib -o "$work/assembler.exe"
"$readobj" --file-headers "$work/assembler.exe" > "$work/assembler.txt"
grep -Fq 'IMAGE_FILE_MACHINE_AMD64' "$work/assembler.txt"
run_windows "$work/assembler.exe"

mkdir "$work/stack"
awk 'BEGIN {
	print "fn useFrame(seed:int64) int64 {"
	for (i = 1; i <= 700; i++) printf "home%d = seed + %d\n", i, i
	print "sum = 0"
	for (i = 1; i <= 700; i++) printf "sum += home%d\n", i
	print "ret sum\n}"
	print "fn main() int64 { if useFrame(0) != 245350 { ret 1 }; ret 73 }"
}' > "$work/stack/main.meh"
pure_build "$work/stack/main.meh" -o "$work/stack.exe"
"$readobj" --unwind "$work/stack.exe" > "$work/stack.txt"
grep -Fq 'SET_FPREG' "$work/stack.txt"
run_windows "$work/stack.exe"

mkdir -p "$work/sync/asm"
cp "$stdlib/runtime/scheduler_sync_windows_x86_64.meh" "$work/sync/"
cp "$stdlib/runtime/asm/scheduler_sync_windows_x86_64.s" "$work/sync/asm/"
cp "$stdlib/runtime/coro_memory_windows_x86_64.meh" "$work/sync/"
sed 's/^fn /@unsafe fn /' "$stdlib/runtime/coro_ready_windows_x86_64.meh" > "$work/sync/coro_ready_windows_x86_64.meh"
printf '@mod runtime\n' > "$work/sync/layout.meh"
sed -n '/^const WindowsFibreWorkerBytes:/p; /^const windowsFibreOwnerOffset:/p' \
	"$stdlib/runtime/coro_fibre_windows_x86_64.meh" >> "$work/sync/layout.meh"
sed -n '/^const CoroDescriptorScheduleNextOffset:/p; /^const CoroDescriptorFromSlabOffset:/p; /^const CoroDescriptorStateOffset:/p; /^const CoroStateDone:/p' \
	"$stdlib/runtime/coro_exec.meh" >> "$work/sync/layout.meh"
cat > "$work/sync/main.meh" <<'MEH'
@mod runtime
extern fn ExitProcess(code:uint32)
fn trapWrite(message:string) {}
fn runtimeAbort() { ExitProcess(134) }
mut marker:int64 = 70
mut freshReady:uint64 = 0
mut programDone:bool = false
mut activeOwner:uint64 = 0
fn coroProgramIsDone() bool { ret programDone }
fn windowsFibreOnRoot(owner:uint64) bool { ret owner == activeOwner }
@unsafe fn coroStateSet(coro:uint64, state:int64) { rawStore32(coro, CoroDescriptorStateOffset, state) }
fn schedWorkerDequeue(sched:uint64) uint64
{
	item = freshReady
	freshReady = 0
	ret item
}

@unsafe fn checkReady() int64
{
	owner = coroMemMap(4096, true)
	if owner == uint(0) { ret 11 }
	other = owner + 128
	first = other + 128
	second = first + 128
	fresh = second + 128
	exec = fresh + 128
	rawStorePtr(first, 0, exec)
	rawStorePtr(second, 0, exec)
	rawStorePtr(exec, windowsFibreOwnerOffset, owner)
	if coroRouteOwnedReady(fresh) { ret 12 }
	if !coroRouteOwnedReady(first) or !coroRouteOwnedReady(second) { ret 13 }
	if coroWorkerTakeReady(0, other, false) != uint(0) { ret 14 }
	freshReady = fresh
	if coroWorkerTakeReady(0, owner, false) != fresh { ret 15 }
	freshReady = fresh
	meh_sched_lock()
	ready = coroWorkerTakeReady(0, owner, true)
	meh_sched_unlock()
	if ready != first or rawLoadPtr(first, CoroDescriptorScheduleNextOffset) != uint(0) { ret 16 }
	if coroWorkerTakeReady(0, owner, false) != fresh { ret 17 }
	if coroWorkerTakeReady(0, owner, false) != second { ret 18 }
	if coroWorkerTakeReady(0, owner, false) != uint(0) { ret 19 }
	if rawLoadPtr(owner, windowsReadyTailOffset) != uint(0) { ret 20 }
	activeOwner = owner
	if coroDeferOwnedRecycle(first) { ret 21 }
	activeOwner = other
	if !coroDeferOwnedRecycle(first) { ret 22 }
	if !coroIsOwnedRecycle(first) or rawLoad32(first, CoroDescriptorStateOffset) != CoroStateDone { ret 23 }
	if coroWorkerTakeReady(0, other, false) != uint(0) { ret 24 }
	if coroWorkerTakeReady(0, owner, false) != first { ret 25 }
	programDone = true
	rawStorePtr(exec, windowsFibreOwnerOffset, 1)
	if !coroRouteOwnedReady(first) { ret 26 }
	if coroMemRelease(owner, 4096) != 0 { ret 27 }
	ret 0
}

@unsafe fn main() int64
{
	meh_sched_lock()
	meh_sched_signal()
	meh_sched_broadcast()
	meh_sched_unlock()
	lock = meh_windows_scheduler_sync_address()
	if lock == uint(0) or (lock & 7) != uint(0) { ret 1 }
	meh_sched_queue_init(lock)
	meh_sched_queue_lock(lock)
	marker += 3
	meh_sched_queue_unlock(lock)
	readyStatus = checkReady()
	if readyStatus != 0 { ret readyStatus }
	ret marker
}
MEH
sync_exe="$work/sync mémoire.exe"
pure_build "$work/sync" -o "$sync_exe"
"$readobj" --coff-imports "$sync_exe" > "$work/sync.txt"
grep -Fq 'Symbol: AcquireSRWLockExclusive' "$work/sync.txt"
grep -Fq 'Symbol: InitializeSRWLock' "$work/sync.txt"
grep -Fq 'Symbol: ReleaseSRWLockExclusive' "$work/sync.txt"
grep -Fq 'Symbol: WakeConditionVariable' "$work/sync.txt"
grep -Fq 'Symbol: WakeAllConditionVariable' "$work/sync.txt"
run_windows "$sync_exe"

mkdir -p "$work/thread"
cp "$stdlib/runtime/asm/host_threads_windows_x86_64.s" "$work/thread/host.s"
cp "$stdlib/runtime/asm/host_tls_windows_x86_64.s" "$work/thread/tls.s"
cp "$stdlib/runtime/asm/callback_address_windows_x86_64.s" "$work/thread/callbacks.s"
cp "$stdlib/runtime/coro_memory_windows_x86_64.meh" "$work/thread/"
cat > "$work/thread/worker.s" <<'ASM'
.text
.globl test_worker_address
test_worker_address:
	leaq test_worker(%rip), %rax
	retq
test_worker:
	subq $40, %rsp
	movq %rdi, 32(%rsp)
	callq meh_tls_worker_get
	testq %rax, %rax
	jnz worker_done
	movq 32(%rsp), %rcx
	callq meh_tls_worker_set
	callq meh_tls_worker_get
	addq $7, %rax
worker_done:
	addq $40, %rsp
	retq
.globl mehfn.resumeOwnedTeardown
.globl mehfn.chanTeardownFinish
.globl mehfn.listTeardownFinish
.globl mehfn.mapTeardownFinish
.globl mehfn.anyBoxTeardownFinish
.globl mehfn.strRelease
mehfn.resumeOwnedTeardown:
mehfn.chanTeardownFinish:
mehfn.listTeardownFinish:
mehfn.mapTeardownFinish:
mehfn.anyBoxTeardownFinish:
	retq
mehfn.strRelease:
	retq
ASM
cat > "$work/thread/main.meh" <<'MEH'
@mod runtime
@asm windows/amd64 "host.s"
@asm windows/amd64 "tls.s"
@asm windows/amd64 "callbacks.s"
@asm windows/amd64 "worker.s"
extern fn meh_native_page_size() int64
extern fn meh_native_processor_count() int64
extern fn meh_native_thread_id() uint64
extern fn sched_yield() int32
extern fn meh_native_thread_create(thread:uint64, attributes:uint64, entry:uint64, argument:uint64) int64
extern fn meh_native_thread_join(thread:uint64, result:uint64) int64
extern fn meh_tls_worker_get() uint64
extern fn meh_tls_worker_set(value:uint64)
extern fn meh_tls_coro_get() uint64
extern fn meh_tls_coro_set(value:uint64)
extern fn meh_tls_stack_limit_get() uint64
extern fn meh_tls_stack_limit_set(value:uint64)
extern fn meh_current_fp() uint64
extern fn meh_runtime_callback_address(index:int64) uint64
extern fn GetCurrentThreadId() uint32
extern fn test_worker_address() uint64

@unsafe fn main() int64
{
	if meh_native_page_size() != RuntimePageSize or meh_native_processor_count() < 1 or sched_yield() != 0 { ret 12 }
	if meh_native_thread_id() != uint64(GetCurrentThreadId()) or meh_current_fp() == 0 { ret 13 }
	first = meh_runtime_callback_address(0)
	if first == 0 or meh_runtime_callback_address(5) == first or meh_runtime_callback_address(5) == 0 { ret 14 }
	if meh_runtime_callback_address(-1) != 0 or meh_runtime_callback_address(6) != 0 { ret 15 }
	slots = coroMemMap(16, true)
	if slots == uint(0) { ret 1 }
	if meh_tls_worker_get() != uint(0) or meh_tls_coro_get() != uint(0) or meh_tls_stack_limit_get() != uint(0) { ret 10 }
	meh_tls_worker_set(29)
	meh_tls_coro_set(31)
	meh_tls_stack_limit_set(37)
	entry = test_worker_address()
	if meh_native_thread_create(slots, 1, entry, 0) == 0 or rawLoad64(slots, 0) != 0 { ret 2 }
	if meh_native_thread_join(0, 0) == 0 { ret 3 }
	arg:uint64 = 0xfedcba9876543210
	if meh_native_thread_create(slots, 0, entry, arg) != 0 { ret 4 }
	handle = uint(rawLoad64(slots, 0))
	if handle == uint(0) or meh_native_thread_join(handle, slots + 8) != 0 { ret 5 }
	if uint(rawLoad64(slots, 8)) != arg + 7 { ret 6 }
	if meh_native_thread_create(slots, 0, entry, 0) != 0 { ret 7 }
	if meh_native_thread_join(uint(rawLoad64(slots, 0)), 0) != 0 { ret 8 }
	if coroMemRelease(slots, 16) != 0 { ret 9 }
	if meh_tls_worker_get() != uint(29) or meh_tls_coro_get() != uint(31) or meh_tls_stack_limit_get() != uint(37) { ret 11 }
	ret 73
}
MEH
pure_build "$work/thread" -o "$work/thread.exe"
"$readobj" --coff-imports --coff-tls-directory --unwind "$work/thread.exe" > "$work/thread.txt"
grep -Fq 'Symbol: CreateThread' "$work/thread.txt"
grep -Fq 'Symbol: GetActiveProcessorCount' "$work/thread.txt"
grep -Fq 'Symbol: WaitForSingleObject' "$work/thread.txt"
grep -Fq 'Symbol: CloseHandle' "$work/thread.txt"
grep -Fq 'SAVE_XMM128 reg=XMM15' "$work/thread.txt"
grep -Fq 'TLSDirectory {' "$work/thread.txt"
run_windows "$work/thread.exe"

mkdir -p "$work/fibre/asm"
sed 's/^fn /@unsafe fn /' "$stdlib/runtime/coro_fibre_windows_x86_64.meh" > "$work/fibre/coro_fibre_windows_x86_64.meh"
sed -e 's/^fn /@unsafe fn /' -e '/^[[:space:]]*trapWrite(/d' \
	"$stdlib/runtime/coro_stack_lifecycle_windows_x86_64.meh" > "$work/fibre/coro_stack_lifecycle_windows_x86_64.meh"
cp "$stdlib/runtime/coro_memory_windows_x86_64.meh" "$work/fibre/"
sed '/^[[:space:]]*trapWrite(/d' "$stdlib/runtime/scheduler_sync_windows_x86_64.meh" > "$work/fibre/scheduler_sync_windows_x86_64.meh"
cp "$stdlib/runtime/asm/coro_fibre_windows_x86_64.s" "$work/fibre/asm/"
cp "$stdlib/runtime/asm/scheduler_sync_windows_x86_64.s" "$work/fibre/asm/"
printf '@mod runtime\n' > "$work/fibre/layout.meh"
sed -n '/^const windowsReady.*Offset:/p' "$stdlib/runtime/coro_ready_windows_x86_64.meh" >> "$work/fibre/layout.meh"
cat > "$work/fibre/entries.s" <<'ASM'
.text
.globl test_fibre_address
test_fibre_address:
	leaq run_fibre(%rip), %rax
	retq
.globl meh_windows_coro_start_address
meh_windows_coro_start_address:
	leaq run_coro_fibre(%rip), %rax
	retq
.seh_proc run_coro_fibre
run_coro_fibre:
	subq $40, %rsp
	.seh_stackalloc 40
	.seh_endprologue
	movq 8(%rdi), %rax
	movq (%rax), %rcx
	callq SwitchToFiber
	ud2
.seh_endproc
.seh_proc run_fibre
run_fibre:
	subq $40, %rsp
	.seh_stackalloc 40
	.seh_endprologue
	movq %rdi, 32(%rsp)
	movq $19, 16(%rdi)
	movq (%rdi), %rax
	movq (%rax), %rcx
	callq SwitchToFiber
	movq 32(%rsp), %rax
	cmpq $23, 16(%rax)
	jne fibre_failed
	movq $0xfedcba9876543210, %rax
	addq $40, %rsp
	retq
fibre_failed:
	xorl %eax, %eax
	addq $40, %rsp
	retq
.seh_endproc
ASM
cat > "$work/fibre/main.meh" <<'MEH'
@mod runtime
@asm windows/amd64 "entries.s"
extern fn test_fibre_address() uint64
extern fn ExitProcess(code:uint32)
fn runtimeAbort() { ExitProcess(134) }
const coroStackReservation:int64 = 1048576
const coroInitialStack:int64 = 65536
mut programDone:bool = false
fn coroProgramIsDone() bool { ret programDone }
fn coroExecAcquire(worker:uint64) uint64 { ret coroMemMap(uint(CoroExecSize), true) }
@unsafe fn meh_memzero_bytes(address:uint64, count:uint64)
{
	for i = uint(0); i < count; i += 8 { rawStore64(address, int(i), 0) }
}

@unsafe fn checkShutdown() int64
{
	owner = coroMemMap(4096, true)
	if owner == uint(0) { ret 31 }
	first = owner + 128
	second = first + 128
	firstExec = second + 128
	secondExec = firstExec + 256
	rawStorePtr(first, 0, firstExec)
	rawStorePtr(second, 0, secondExec)
	rawStorePtr(first, 8, owner)
	rawStorePtr(second, 8, owner)
	coroWorkerStackEnter(owner)
	if !coroWorkerSchedulerEnter() { ret 32 }
	coroPrepareWorkerStack(0, first, owner)
	coroPrepareWorkerStack(0, second, owner)
	if rawLoad64(owner, windowsFibreChildrenOffset) != 2 { ret 33 }
	if !windowsFibreResume(owner, firstExec) or !windowsFibreResume(owner, secondExec) { ret 39 }
	coroReleaseStack(firstExec, 0)
	if rawLoad64(owner, windowsFibreChildrenOffset) != 1 { ret 34 }
	programDone = true
	coroWorkerSchedulerLeave()
	if coroWorkerSchedulerEnter() { ret 35 }
	coroWorkerStackLeave(owner)
	if IsThreadAFiber() != 0 or rawLoad64(owner, windowsFibreChildrenOffset) != 0 { ret 36 }
	if rawLoadPtr(secondExec, windowsFibreHandleOffset) != uint(0) or
		rawLoadPtr(owner, windowsWorkerFibreListOffset) != uint(0) { ret 37 }
	if coroMemRelease(owner, 4096) != 0 { ret 38 }
	ret 0
}

@unsafe fn main() int64
{
	worker = coroMemMap(256, true)
	if worker == uint(0) { ret 1 }
	other = worker + uint(WindowsFibreWorkerBytes)
	fibre = other + uint(WindowsFibreWorkerBytes)
	parameters = fibre + uint(WindowsFibreBytes)
	rawStorePtr(parameters, 0, worker)
	if !windowsFibreWorkerEnter(worker) or windowsFibreWorkerEnter(worker) { ret 2 }
	if !windowsFibreWorkerEnter(other) { ret 3 }
	if !windowsFibreCreate(worker, fibre, test_fibre_address(), parameters, 1048576, 65536) { ret 4 }
	if windowsFibreResume(other, fibre) or windowsFibreWorkerLeave(worker) or windowsFibrePark(fibre) { ret 5 }
	if !windowsFibreWorkerLeave(other) or IsThreadAFiber() == 0 { ret 6 }
	if !windowsFibreResume(worker, fibre) or rawLoad64(parameters, 16) != 19 { ret 7 }
	threadID = int(GetCurrentThreadId())
	rawStore32(worker, windowsFibreThreadOffset, threadID + 1)
	if windowsFibreResume(worker, fibre) or windowsFibreDelete(worker, fibre) { ret 8 }
	rawStore32(worker, windowsFibreThreadOffset, threadID)
	rawStore64(parameters, 16, 23)
	if !windowsFibreResume(worker, fibre) or rawLoadPtr(fibre, WindowsFibreResultOffset) != uint(0xfedcba9876543210) { ret 10 }
	if windowsFibreResume(worker, fibre) or !windowsFibreDelete(worker, fibre) { ret 11 }
	if !windowsFibreCreate(worker, fibre, test_fibre_address(), parameters, 1048576, 65536) { ret 12 }
	if !windowsFibreResume(worker, fibre) or !windowsFibreDelete(worker, fibre) { ret 13 }
	if !windowsFibreWorkerLeave(worker) or IsThreadAFiber() != 0 { ret 14 }
	if coroMemRelease(worker, 256) != 0 { ret 15 }
	shutdownStatus = checkShutdown()
	if shutdownStatus != 0 { ret shutdownStatus }
	ret 73
}
MEH
pure_build "$work/fibre" -o "$work/fibre.exe"
"$readobj" --coff-imports --unwind "$work/fibre.exe" > "$work/fibre.txt"
grep -Fq 'Symbol: ConvertThreadToFiberEx' "$work/fibre.txt"
grep -Fq 'Symbol: CreateFiberEx' "$work/fibre.txt"
grep -Fq 'Symbol: SwitchToFiber' "$work/fibre.txt"
grep -Fq 'Symbol: DeleteFiber' "$work/fibre.txt"
grep -Fq 'SAVE_XMM128 reg=XMM15' "$work/fibre.txt"
run_windows "$work/fibre.exe"

cp "$work/console.exe" "$work/previous.exe"
printf '\n.rva unresolved_symbol\n' >> "$work/console/data.s"
if pure_build "$work/console/main.meh" -F -o "$work/console.exe" > "$work/failure.log" 2>&1; then
	printf 'Failed link published a new image\n' >&2
	exit 1
fi
grep -Fq 'unresolved_symbol' "$work/failure.log"
cmp "$work/previous.exe" "$work/console.exe"

cat > "$work/provider/mehkfile" <<'MEHK'
@inc mehk
fn targets()
{
	p = mehk.Project("example.test/win64")
	dll = p.SharedLibrary("weights")
	dll.Source("weights.meh")
	mehk.AddProject(p)
}
MEHK
cat > "$work/provider/weights.meh" <<'MEH'
fn Mix(a:int64,b:float64,c:int64,d:float64,e:int64,f:float64) int64
{
	ret a + int64(b)*2 + c*3 + int64(d)*4 + e*5 + int64(f)*6
}
MEH
pure_build "$work/provider" -o "$work/weights.dll"
test -s "$work/weights.lib"
check_dll_cache "$work/weights" pure_build "$work/provider"
"$readobj" --coff-exports --unwind "$work/weights.dll" > "$work/dll.txt"
grep -Fq 'Name: weights.Mix' "$work/dll.txt"
grep -Fq 'SAVE_XMM128' "$work/dll.txt"
"$compiler" lib abi "$work/weights.dll" > "$work/abi.json"
grep -Fq '"runtimeOwnership":"none"' "$work/abi.json"
cat > "$work/consumer/main.meh" <<'MEH'
@dynlib "../weights.dll"
extern fn Mix(a:int64,b:float64,c:int64,d:float64,e:int64,f:float64) int64
fn main() int64
{
	if Mix(1,2.0,3,4.0,5,6.0) != 91 { ret 1 }
	ret 73
}
MEH
pure_build "$work/consumer/main.meh" -o "$work/consumer.exe"
"$readobj" --coff-imports "$work/consumer.exe" > "$work/consumer.txt"
grep -Fq 'Name: weights.dll' "$work/consumer.txt"
run_windows "$work/consumer.exe"
rm "$work/consumer.exe"
pure_build "$work/consumer/main.meh" -o "$work/consumer.exe" > "$work/consumer-warm.log" 2>&1
grep -Fq 'consumer.exe: up to date (cached)' "$work/consumer-warm.log"
run_windows "$work/consumer.exe"
mv "$work/weights.lib" "$work/weights.saved.lib"
if pure_build "$work/consumer/main.meh" -o "$work/consumer.exe" > "$work/consumer-missing.log" 2>&1; then
	printf 'Windows cache concealed a removed import library\n' >&2
	exit 1
fi
grep -Fq 'weights.lib:' "$work/consumer-missing.log"
mv "$work/weights.saved.lib" "$work/weights.lib"

pure_build "$work/provider" -o "$work/scale-weights.dll"
test -s "$work/scale-weights.lib"
check_dll_cache "$work/scale-weights" pure_build "$work/provider"
"$readobj" --coff-exports --unwind "$work/scale-weights.dll" > "$work/hyphenated-dll.txt"
grep -Fq 'Name: scale-weights.Mix' "$work/hyphenated-dll.txt"
grep -Fq 'SAVE_XMM128' "$work/hyphenated-dll.txt"
sed 's@../weights.dll@../scale-weights.dll@' "$work/consumer/main.meh" > "$work/consumer/hyphenated.meh"
pure_build "$work/consumer/hyphenated.meh" -o "$work/hyphenated-consumer.exe"
run_windows "$work/hyphenated-consumer.exe"

mkdir "$work/static"
cp "$work/provider/weights.meh" "$work/static/weights.meh"
sed 's/SharedLibrary/StaticLibrary/' "$work/provider/mehkfile" > "$work/static/mehkfile"
pure_build "$work/static" -o "$work/static/weights.lib"
cp "$work/static/weights.lib" "$work/static-original.lib"
rm "$work/static/weights.lib"
pure_build "$work/static" -o "$work/static/weights.lib" > "$work/static-warm.log" 2>&1
grep -Fq 'up to date (cached)' "$work/static-warm.log"
cmp "$work/static-original.lib" "$work/static/weights.lib"
"$readobj" --symbols "$work/static/weights.lib" > "$work/static.txt"
grep -Fq 'Name: weights.Mix' "$work/static.txt"
test ! -s "$MEH_WINDOWS_TOOL_LOG"

mkdir "$work/mixed/include"
printf '#define STEP 2\n' > "$work/mixed/include/step.h"
printf '#include "step.h"\n' > "$work/mixed/include/config.h"
cat > "$work/mixed/fixture.c" <<'C'
#include "include/config.h"
long long fixture(long long a, double b, long long c, double d, long long e, double f)
{
	return a + (long long)b*STEP + c*3 + (long long)d*4 + e*5 + (long long)f*6;
}
C
cat > "$work/mixed/variant.cpp" <<'CPP'
#if __has_include("override.h")
#include "override.h"
#else
#define VALUE 73
#endif
template<int N> int value() { return N; }
extern "C" int native_variant() { return value<VALUE>(); }
CPP
cat > "$work/mixed/main.meh" <<'MEH'
@impl c fixture "fixture.c"
@impl cpp native_variant "variant.cpp"
extern fn fixture(a:int64,b:float64,c:int64,d:float64,e:int64,f:float64) int64
extern fn native_variant() int32
fn main() int64
{
	if fixture(1,2.0,3,4.0,5,6.0) != 91 { ret 1 }
	ret int64(native_variant())
}
MEH
build_mixed() {
	build "$work/mixed/main.meh" --cc "$clang" --sysroot "$work/sdk" --verbose -o "$work/mixed.exe"
}
build_mixed > "$work/mixed-cold.log" 2>&1 || { cat "$work/mixed-cold.log" >&2; exit 1; }
run_windows "$work/mixed.exe"
cp "$work/mixed.exe" "$work/mixed-original.exe"
rm "$work/mixed.exe"
build_mixed > "$work/mixed-warm.log" 2>&1
grep -Fq 'up to date (cached)' "$work/mixed-warm.log"
grep -Fq ' -E ' "$work/mixed-warm.log"
if grep -Fq ' -c ' "$work/mixed-warm.log"; then exit 1; fi
cmp "$work/mixed.exe" "$work/mixed-original.exe"
mv "$work/mixed/include/config.h" "$work/mixed/config-saved.h"
if build_mixed > "$work/mixed-missing-header.log" 2>&1; then exit 1; fi
grep -Fq 'config.h' "$work/mixed-missing-header.log"
cmp "$work/mixed.exe" "$work/mixed-original.exe"
mv "$work/mixed/config-saved.h" "$work/mixed/include/config.h"
printf '#define STEP 3\n' > "$work/mixed/include/step.h"
build_mixed > "$work/mixed-recompile.log" 2>&1
grep -Fq ' -x cpp-output -c ' "$work/mixed-recompile.log"
if cmp -s "$work/mixed.exe" "$work/mixed-original.exe"; then exit 1; fi
if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
	code=0
	"$WINDOWS_AMD64_RUNNER" "$work/mixed.exe" || code=$?
	test "$code" = 1
fi
printf '#define STEP 2\n' > "$work/mixed/include/step.h"
printf '#define VALUE 75\n' > "$work/mixed/override.h"
build_mixed > "$work/mixed-new-header.log" 2>&1
grep -Fq ' -x c++-cpp-output -c ' "$work/mixed-new-header.log"
if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
	code=0
	"$WINDOWS_AMD64_RUNNER" "$work/mixed.exe" || code=$?
	test "$code" = 75
fi
cat > "$work/mixed/clang-wrapper" <<'SH'
#!/bin/sh
exec "$WINDOWS_TEST_CLANG" "$@"
SH
chmod +x "$work/mixed/clang-wrapper"
WINDOWS_TEST_CLANG="$clang" build "$work/mixed/main.meh" --cc "$work/mixed/clang-wrapper" \
	--cxx "$work/mixed/clang-wrapper" --sysroot "$work/sdk" --verbose -o "$work/wrapped.exe" > "$work/mixed-wrapper.log" 2>&1
grep -Fq ' -c ' "$work/mixed-wrapper.log"
if grep -Fq ' -E ' "$work/mixed-wrapper.log"; then exit 1; fi

sh "$root/tests/toolchain/windows_debug_info_test.sh" "$compiler" "$stdlib" "$work/debug-info" "$clang"
sh "$root/tests/toolchain/windows_mehk_auto_exports_test.sh" "$compiler" "$stdlib" "$work/mehk-auto-exports" "$clang"

if [ -n "$mld" ]; then
	sh "$root/tests/toolchain/windows_def_test.sh" "$compiler" "$stdlib" "$mld" "$work/definition" "$clang"
	sh "$root/tests/toolchain/windows_exe_exports_test.sh" "$compiler" "$stdlib" "$mld" "$work/exe-exports" "$clang"
	sh "$root/tests/toolchain/windows_image_options_test.sh" "$compiler" "$stdlib" "$mld" "$work/image-options" "$clang"
	sh "$root/tests/toolchain/windows_delay_imports_test.sh" "$compiler" "$stdlib" "$mld" "$work/delay-imports" "$clang"
	sh "$root/tests/toolchain/windows_load_config_test.sh" "$compiler" "$stdlib" "$mld" "$work/load-config" "$clang"
	sh "$root/tests/toolchain/windows_guard_test.sh" "$compiler" "$stdlib" "$mld" "$work/guard" "$clang"
	sh "$root/tests/toolchain/windows_long_import_test.sh" "$compiler" "$stdlib" "$mld" "$work/long-imports" "$clang"
	sh "$root/tests/toolchain/windows_local_import_test.sh" "$compiler" "$stdlib" "$mld" "$work/local-imports" "$clang"
	sh "$root/tests/toolchain/windows_direct_dll_test.sh" "$compiler" "$stdlib" "$mld" "$work/direct-dll" "$clang"
	sh "$root/tests/toolchain/windows_pseudo_reloc_test.sh" "$mld" "$work/pseudo-reloc" "$clang"
	sh "$root/tests/toolchain/windows_mingw_lists_test.sh" "$mld" "$work/mingw-lists" "$clang" "$compiler" "$stdlib"
	sh "$root/tests/toolchain/windows_library_options_test.sh" "$compiler" "$stdlib" "$mld" "$work/library-options" "$clang"
	sh "$root/tests/toolchain/windows_qualified_library_test.sh" "$compiler" "$stdlib" "$mld" "$work/qualified-library" "$clang"
	sh "$root/tests/toolchain/windows_library_exclusion_test.sh" "$compiler" "$stdlib" "$mld" "$work/library-exclusion" "$clang"
	sh "$root/tests/toolchain/windows_mingw_unwind_test.sh" "$mld" "$work/mingw-unwind" "$clang"
	sh "$root/tests/toolchain/windows_mingw_weak_test.sh" "$compiler" "$stdlib" "$mld" "$work/mingw-weak" "$clang"
	sh "$root/tests/toolchain/windows_reference_optimisations_test.sh" "$compiler" "$stdlib" "$mld" "$work/reference-optimisations" "$clang"
	sh "$root/tests/toolchain/windows_icf_test.sh" "$compiler" "$stdlib" "$mld" "$work/icf" "$clang"
	sh "$root/tests/toolchain/windows_coff_padding_test.sh" "$compiler" "$stdlib" "$mld" "$work/coff-padding" "$clang"
	sh "$root/tests/toolchain/windows_subsystem_test.sh" "$compiler" "$stdlib" "$mld" "$work/subsystem" "$clang"
	sh "$root/tests/toolchain/windows_entry_test.sh" "$compiler" "$stdlib" "$mld" "$work/entry" "$clang"
	llvm_bin=$(dirname "$readobj")
	resource_dir="$work/resources"
	mkdir "$resource_dir"
	(
		cd "$resource_dir"
		printf 'resource bytes' > payload.bin
		: > empty.bin
		printf 'LANGUAGE 9, 1\n73 RCDATA "payload.bin"\n' > payload.rc
		printf 'LANGUAGE 9, 1\n74 RCDATA "empty.bin"\n' > empty.rc
		for resource in payload empty; do
			"$llvm_bin/llvm-rc" /fo "$resource.res" "$resource.rc"
			"$llvm_bin/llvm-cvtres" /machine:x64 "/out:$resource.obj" "$resource.res"
		done
		cp payload.obj converted.res
		"$mld" --pe --dll -o converted.dll converted.res
		"$mld" --pe --dll -o empty.dll empty.obj
		"$readobj" --coff-resources converted.dll > resources.txt
		grep -Fq 'Name: (ID 73)' resources.txt
		grep -Fq 'resource bytes' resources.txt
		"$readobj" --coff-resources empty.dll > empty.txt
		grep -Fq 'Name: (ID 74)' empty.txt
		grep -Fq 'DataSize: 0' empty.txt
		for second in empty.obj empty.res; do
			if "$mld" --pe --dll -o ambiguous.dll payload.obj "$second" > ambiguous.log 2>&1; then
				printf 'PE link accepted additional resources with a preconverted resource object\n' >&2
				exit 1
			fi
			grep -Fq 'multiple resource objects' ambiguous.log
		done
		printf 'other language' > other.bin
		cat > extra.rc <<'RC'
LANGUAGE 7, 1
73 RCDATA "other.bin"
ZULU CUSTOM "payload.bin"
ALPHA CUSTOM "other.bin"
RC
		"$llvm_bin/llvm-rc" /fo extra.res extra.rc
		"$mld" --pe --dll -o resources.dll payload.res extra.res empty.res
		"$mld" --pe --dll -o reverse.dll empty.res extra.res payload.res
		cmp resources.dll reverse.dll
		"$readobj" --coff-resources resources.dll > merged.txt
		grep -Fq 'Name: (ID 74)' merged.txt
		grep -Fq 'other language' merged.txt
		if "$mld" --pe --dll -o duplicate.dll payload.res payload.res > duplicate.log 2>&1; then
			printf 'PE link accepted duplicate resource identifiers\n' >&2
			exit 1
		fi
		grep -Fq 'duplicate resource type, name and language' duplicate.log
		test ! -e duplicate.dll
		dd if=payload.res of=truncated.res bs=1 count=65 2>/dev/null
		if "$mld" --pe --dll -o truncated.dll truncated.res > truncated.log 2>&1; then
			printf 'PE link accepted truncated resource data\n' >&2
			exit 1
		fi
		grep -Fq 'truncated resource data' truncated.log
		test ! -e truncated.dll
		cat > winapi.def <<'DEF'
LIBRARY KERNEL32.dll
EXPORTS
	GetModuleHandleA
	LoadLibraryExA
	FindResourceA
	FindResourceExA
	SizeofResource
	LoadResource
	LockResource
	FreeLibrary
DEF
		"$llvm_bin/llvm-dlltool" -m i386:x86-64 -d winapi.def -l resource_winapi.lib
		cp "$root/tests/toolchain/fixtures/windows_resources.c" probe.c
		cat > main.meh <<'MEH'
@link windows resource_winapi
@impl c read_resources "probe.c"
extern fn read_resources() int32
fn main() int64 { ret int64(read_resources()) }
MEH
		cat > mehkfile <<'MEHK'
@inc mehk
fn targets()
{
	p = mehk.Project("win/resources")
	app = p.Binary("probe")
	app.Source("main.meh")
	app.LinkFlags("release", "payload.res extra.res empty.res")
	mehk.AddProject(p)
}
MEHK
		build . --cc "$clang" --sysroot "$work/sdk" -o "$resource_dir/probe.exe"
		run_windows "$resource_dir/probe.exe"
	)
	mkdir -p "$work/defaultlib/sdk/lib" "$work/defaultlib/client" "$work/defaultlib/standalone"
	cat > "$work/defaultlib/client/client.c" <<'C'
#pragma comment(linker, "/defaultlib:\"VENDOR CORE\"")
int vendor_head(void), vendor_tail(void);
long long use_defaultlibs(void) { return vendor_tail() + vendor_head(); }
C
	cat > "$work/defaultlib/core.c" <<'C'
#pragma comment(linker, "/defaultlib:tail0.lib")
int vendor_tail(void);
int vendor_head(void) { return 71 + vendor_tail(); }
C
	printf 'int vendor_tail(void) { return 1; }\n' > "$work/defaultlib/tail.c"
	cat > "$work/defaultlib/reject-name.c" <<'C'
#pragma comment(linker, "/nodefaultlib:\"Vendor Core.lib\"")
C
	printf '#pragma comment(linker, "/nodefaultlib")\n' > "$work/defaultlib/reject.c"
	for part in client/client core tail reject reject-name; do
		"$clang" --target=x86_64-pc-windows-msvc -c "$work/defaultlib/$part.c" -o "$work/defaultlib/$part.obj"
	done
	default_ar=$(sh "$root/scripts/llvm-tool.sh" llvm-ar)
	"$default_ar" rcs "$work/defaultlib/sdk/lib/vendor core.lib" "$work/defaultlib/core.obj"
	"$default_ar" rcs "$work/defaultlib/sdk/lib/tail0.lib" "$work/defaultlib/tail.obj"
	"$mld" --pe --dll --export use_defaultlibs --library-path "$work/defaultlib/sdk/lib" \
		-o "$work/defaultlib/standalone/vendor.dll" "$work/defaultlib/client/client.obj"
	if "$mld" --pe --dll --export use_defaultlibs -o "$work/defaultlib/missing.dll" \
		"$work/defaultlib/client/client.obj" > "$work/defaultlib/missing.log" 2>&1; then
		printf 'PE link accepted a missing default library\n' >&2
		exit 1
	fi
	grep -Fqi 'default library not found: VENDOR CORE.lib' "$work/defaultlib/missing.log"
	if "$mld" --pe --dll --export use_defaultlibs --library-path "$work/defaultlib/sdk/lib" \
		-o "$work/defaultlib/excluded.dll" "$work/defaultlib/client/client.obj" \
		"$work/defaultlib/reject-name.obj" > "$work/defaultlib/excluded.log" 2>&1; then
		printf 'PE link loaded a library excluded by name\n' >&2
		exit 1
	fi
	grep -Fq 'undefined or discarded symbol vendor_' "$work/defaultlib/excluded.log"
	"$mld" --pe --dll --export use_defaultlibs -o "$work/defaultlib/explicit.dll" \
		"$work/defaultlib/client/client.obj" "$work/defaultlib/reject.obj" \
		"$work/defaultlib/sdk/lib/vendor core.lib" "$work/defaultlib/sdk/lib/tail0.lib"
	mkdir "$work/defaultlib/cached-client"
	"$default_ar" rcs "$work/defaultlib/cached-client/entry.lib" "$work/defaultlib/client/client.obj"
	cat > "$work/defaultlib/cached-client/main.meh" <<'MEH'
@link windows entry
extern fn use_defaultlibs() int64
fn main() int64 { ret use_defaultlibs() }
MEH
	build "$work/defaultlib/cached-client/main.meh" --sysroot "$work/defaultlib/sdk" -o "$work/defaultlib/cache-probe.exe"
	run_windows "$work/defaultlib/cache-probe.exe"
	cp "$work/defaultlib/cache-probe.exe" "$work/defaultlib/cache-probe.saved.exe"
	rm "$work/defaultlib/cache-probe.exe"
	build "$work/defaultlib/cached-client/main.meh" --sysroot "$work/defaultlib/sdk" -o "$work/defaultlib/cache-probe.exe" > "$work/defaultlib/cache-warm.log" 2>&1
	grep -Fq 'cache-probe.exe: up to date (cached)' "$work/defaultlib/cache-warm.log"
	cmp "$work/defaultlib/cache-probe.saved.exe" "$work/defaultlib/cache-probe.exe"
	mv "$work/defaultlib/sdk/lib/tail0.lib" "$work/defaultlib/tail-saved.lib"
	if build "$work/defaultlib/cached-client/main.meh" --sysroot "$work/defaultlib/sdk" -o "$work/defaultlib/cache-probe.exe" > "$work/defaultlib/cache-probe.log" 2>&1; then
		printf 'Windows cache concealed a removed default library\n' >&2
		exit 1
	fi
	grep -Fqi 'default library not found: tail0.lib' "$work/defaultlib/cache-probe.log"
	cmp "$work/defaultlib/cache-probe.saved.exe" "$work/defaultlib/cache-probe.exe"
	mv "$work/defaultlib/tail-saved.lib" "$work/defaultlib/sdk/lib/tail0.lib"
	printf 'int vendor_tail(void) { return 2; }\n' > "$work/defaultlib/tail-shadow.c"
	"$clang" --target=x86_64-pc-windows-msvc -c "$work/defaultlib/tail-shadow.c" -o "$work/defaultlib/tail-shadow.obj"
	"$default_ar" rcs "$work/defaultlib/cached-client/tail0.lib" "$work/defaultlib/tail-shadow.obj"
	build "$work/defaultlib/cached-client/main.meh" --sysroot "$work/defaultlib/sdk" -o "$work/defaultlib/cache-probe.exe" > "$work/defaultlib/cache-shadow.log" 2>&1
	if grep -Fq 'up to date (cached)' "$work/defaultlib/cache-shadow.log" ||
		cmp -s "$work/defaultlib/cache-probe.saved.exe" "$work/defaultlib/cache-probe.exe"; then
		printf 'Windows cache concealed a higher-priority default library\n' >&2
		exit 1
	fi
	if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
		code=0
		"$WINDOWS_AMD64_RUNNER" "$work/defaultlib/cache-probe.exe" || code=$?
		test "$code" = 75
	fi
	rm "$work/defaultlib/cached-client/tail0.lib"
	build "$work/defaultlib/cached-client/main.meh" --sysroot "$work/defaultlib/sdk" -o "$work/defaultlib/cache-probe.exe"
	cmp "$work/defaultlib/cache-probe.saved.exe" "$work/defaultlib/cache-probe.exe"
	mkdir "$work/defaultlib/cached-dll"
	cp "$work/defaultlib/cached-client/entry.lib" "$work/defaultlib/cached-dll/"
	printf 'int native_bias(void) { return 0; }\n' > "$work/defaultlib/cached-dll/native.c"
	cat > "$work/defaultlib/cached-dll/mehkfile" <<'MEHK'
@inc mehk
fn targets()
{
	p = mehk.Project("example.test/windows-default-libraries")
	dll = p.SharedLibrary("vendor")
	dll.Source("vendor.meh")
	mehk.AddProject(p)
}
MEHK
	cat > "$work/defaultlib/cached-dll/vendor.meh" <<'MEH'
@link windows entry
@impl c native_bias "native.c"
extern fn use_defaultlibs() int64
extern fn native_bias() int32
fn Probe() int64 { ret use_defaultlibs() + int64(native_bias()) }
MEH
	build "$work/defaultlib/cached-dll" --cc "$clang" --sysroot "$work/defaultlib/sdk" -o "$work/defaultlib/cached-vendor.dll"
	check_dll_cache "$work/defaultlib/cached-vendor" build "$work/defaultlib/cached-dll" --cc "$clang" --sysroot "$work/defaultlib/sdk"
	# Keep the compiler's automatic C source selection away from the archive producers.
	rm "$work/defaultlib/client/client.obj"
	cat > "$work/defaultlib/client/main.meh" <<'MEH'
@impl c use_defaultlibs "client.c"
extern fn use_defaultlibs() int64
fn main() int64 { ret use_defaultlibs() }
MEH
	build "$work/defaultlib/client/main.meh" --cc "$clang" --sysroot "$work/defaultlib/sdk" -o "$work/defaultlib/consumer.exe"
	run_windows "$work/defaultlib/consumer.exe"

	mkdir -p "$work/versioned-sdk/client"
	for version in 10.0.9999.0 10.0.10000.0; do
		mkdir -p "$work/versioned-sdk/Include/$version/um" "$work/versioned-sdk/Lib/$version/um/x64"
	done
	printf '#define SDK_BIAS 17\n' > "$work/versioned-sdk/Include/10.0.9999.0/um/probe.h"
	printf '#define SDK_BIAS 7\n' > "$work/versioned-sdk/Include/10.0.10000.0/um/probe.h"
	printf 'int sdk_value(void) { return 66; }\n' > "$work/versioned-sdk/provider.c"
	"$clang" --target=x86_64-pc-windows-msvc -c "$work/versioned-sdk/provider.c" -o "$work/versioned-sdk/provider.obj"
	"$default_ar" rcs "$work/versioned-sdk/Lib/10.0.10000.0/um/x64/sdkprobe.lib" "$work/versioned-sdk/provider.obj"
	cat > "$work/versioned-sdk/client/main.meh" <<'MEH'
@link windows sdkprobe
@impl c sdk_client "client.c"
extern fn sdk_client() int64
fn main() int64 { ret sdk_client() }
MEH
	cat > "$work/versioned-sdk/client/client.c" <<'C'
#include <probe.h>
int sdk_value(void);
long long sdk_client(void) { return sdk_value() + SDK_BIAS; }
C
	build "$work/versioned-sdk/client/main.meh" --cc "$clang" --sysroot "$work/versioned-sdk" -o "$work/versioned-sdk/consumer.exe"
	run_windows "$work/versioned-sdk/consumer.exe"

	mkdir -p "$work/alternate/client" "$work/alternate/strong"
	cat > "$work/alternate/provider.c" <<'C'
#pragma comment(linker, "/alternatename:fixture_hook=fixture_default")
#pragma comment(linker, "/alternatename:fixture_default=fixture_fallback")
#pragma comment(linker, "/alternatename:unused_hook=unused_target")
#pragma comment(linker, "/export:aliased_hook=fixture_hook")
long long fixture_hook(void), fixture_late(void);
__declspec(dllexport) long long call_hook(void)
{
	return fixture_hook() + fixture_late();
}
C
	cat > "$work/alternate/fallback.c" <<'C'
#pragma comment(linker, "/alternatename:fixture_late=fixture_extra")
long long fixture_fallback(void) { return 36; }
C
	printf 'long long fixture_extra(void) { return 1; }\n' > "$work/alternate/extra.c"
	cat > "$work/alternate/override.c" <<'C'
#pragma comment(linker, "/alternatename:fixture_late=fixture_extra")
long long fixture_hook(void) { return 36; }
C
	for part in provider fallback extra override; do
		"$clang" --target=x86_64-pc-windows-msvc -c "$work/alternate/$part.c" -o "$work/alternate/$part.obj"
	done
	alternate_ar=$(sh "$root/scripts/llvm-tool.sh" llvm-ar)
	"$alternate_ar" rcs "$work/alternate/defaults.lib" "$work/alternate/fallback.obj" "$work/alternate/extra.obj"
	"$mld" --pe --dll -o "$work/alternate/hooks.dll" "$work/alternate/provider.obj" "$work/alternate/defaults.lib"
	cp "$work/alternate/hooks.lib" "$work/alternate/client/"
	cat > "$work/alternate/client/client.c" <<'C'
#pragma comment(linker, "/alternatename:client_hook=aliased_hook")
long long client_hook(void), call_hook(void);
long long use_hooks(void) { return call_hook() + client_hook(); }
C
	cat > "$work/alternate/client/main.meh" <<'MEH'
@link windows hooks
@impl c use_hooks "client.c"
extern fn use_hooks() int64
fn main() int64 { ret use_hooks() }
MEH
	build "$work/alternate/client/main.meh" --cc "$clang" --sysroot "$work/sdk" -o "$work/alternate/fallback.exe"
	run_windows "$work/alternate/fallback.exe"
	# Supply the original symbol through an archive and omit the fallback.
	"$alternate_ar" rcs "$work/alternate/strong.lib" "$work/alternate/override.obj" "$work/alternate/extra.obj"
	"$mld" --pe --dll -o "$work/alternate/strong/hooks.dll" "$work/alternate/provider.obj" "$work/alternate/strong.lib"
	cp "$work/alternate/fallback.exe" "$work/alternate/strong/consumer.exe"
	run_windows "$work/alternate/strong/consumer.exe"
	printf '#pragma comment(linker, "/alternatename:fixture_fallback=fixture_hook")\n' > "$work/alternate/cycle.c"
	"$clang" --target=x86_64-pc-windows-msvc -c "$work/alternate/cycle.c" -o "$work/alternate/cycle.obj"
	if "$mld" --pe --dll -o "$work/alternate/cycle.dll" "$work/alternate/provider.obj" "$work/alternate/cycle.obj" \
		> "$work/alternate/cycle.log" 2>&1; then
		printf 'PE link accepted a cyclic alternate name\n' >&2
		exit 1
	fi
	grep -Fq 'cyclic alternate name:' "$work/alternate/cycle.log"

	mkdir -p "$work/comdat/direct" "$work/comdat/reversed" "$work/comdat/archive"
	cat > "$work/comdat/small.s" <<'ASM'
.section .text$select,"xr",largest,choose_largest
.globl choose_largest
choose_largest:
	movl payload(%rip), %eax
	retq
.section .text$aux,"xr",associative,choose_largest
.globl displaced
displaced:
	movl $74, %eax
	retq
.section .rdata$assoc,"dr",associative,displaced
payload:
	.long 74
	.quad discarded_dependency
.text
.globl use_displaced
use_displaced:
	jmp displaced
ASM
	cat > "$work/comdat/large.s" <<'ASM'
.section .text$select,"xr",largest,choose_largest
.globl choose_largest
choose_largest:
	movl payload(%rip), %eax
	retq
	.zero 16
.section .rdata$assoc,"dr",associative,choose_largest
payload:
	.long 70
.text
.globl force_member
force_member:
	retq
ASM
	sed 's/,largest,/,discard,/' "$work/comdat/small.s" > "$work/comdat/any.s"
	printf 'long long displaced(void) { return 3; }\n' > "$work/comdat/fallback.c"
	for part in small.s large.s any.s fallback.c; do
		"$clang" --target=x86_64-pc-windows-msvc -c "$work/comdat/$part" -o "$work/comdat/${part%.*}.obj"
	done
	"$default_ar" rcs "$work/comdat/large.lib" "$work/comdat/large.obj"
	"$default_ar" rcs "$work/comdat/fallback.lib" "$work/comdat/fallback.obj"
	"$mld" --pe --dll --export choose_largest --export use_displaced -o "$work/comdat/direct/choice.dll" \
		"$work/comdat/small.obj" "$work/comdat/large.obj" "$work/comdat/fallback.lib"
	"$mld" --pe --dll --export choose_largest --export use_displaced -o "$work/comdat/reversed/choice.dll" \
		"$work/comdat/large.obj" "$work/comdat/any.obj" "$work/comdat/fallback.lib"
	# The archive is needed for another export after 'displaced' initially binds
	# to the smaller group. Removing it must cause a new search for 'displaced'.
	"$mld" --pe --dll --export choose_largest --export use_displaced --export displaced --export force_member \
		-o "$work/comdat/archive/choice.dll" "$work/comdat/any.obj" "$work/comdat/large.lib" "$work/comdat/fallback.lib"
	cat > "$work/comdat/direct/main.meh" <<'MEH'
@link windows choice
extern fn choose_largest() int64
extern fn use_displaced() int64
fn main() int64 { ret choose_largest() + use_displaced() }
MEH
	pure_build "$work/comdat/direct/main.meh" -o "$work/comdat/direct/client.exe"
	for variant in direct reversed archive; do
		if [ "$variant" != direct ]; then cp "$work/comdat/direct/client.exe" "$work/comdat/$variant/client.exe"; fi
		run_windows "$work/comdat/$variant/client.exe"
	done

	# A local leader and its associative data belong to their input object.
	# Exact-match comparison uses bytes, even with different relocation targets.
	mkdir "$work/comdat-compat"
	for name in a b; do
		value=30; [ "$name" = a ] || value=43
		cat > "$work/comdat-compat/$name.s" <<ASM
.section .text\$private,"xr",discard,private_probe
private_probe:
	movl private_data(%rip), %eax
	retq
.section .rdata\$private,"dr",associative,private_probe
private_data:
	.long $value
.text
.globl public_$name
public_$name:
	jmp private_probe
ASM
		cat > "$work/comdat-compat/exact-$name.s" <<ASM
.section .text\$exact,"xr",same_contents,exact_probe
.globl exact_probe
exact_probe:
	jmp exact_target_$name
.text
.globl exact_target_$name
exact_target_$name:
	movl \$$value, %eax
	retq
ASM
		for stem in "$name" "exact-$name"; do
			"$clang" --target=x86_64-pc-windows-msvc -c "$work/comdat-compat/$stem.s" -o "$work/comdat-compat/$stem.obj"
		done
	done
	mkdir "$work/comdat-compat/inputs"
	cat > "$work/comdat-compat/inputs/size-clang.c" <<'C'
__declspec(selectany) int mixed_data = 71;
int same_size_probe(void) { return mixed_data; }
C
	cat > "$work/comdat-compat/inputs/size-gnu.s" <<'ASM'
.section .data$mixed_data,"dw",same_size,mixed_data
.p2align 4
.globl mixed_data
mixed_data:
	.long 73
	.zero 12
ASM
	sed -e 's/\.long 73/.quad 73/' -e 's/\.zero 12/.zero 8/' "$work/comdat-compat/inputs/size-gnu.s" > "$work/comdat-compat/inputs/size-gnu-large.s"
	sed -e 's/same_size/discard/' -e '/\.p2align/d' -e '/\.zero/d' "$work/comdat-compat/inputs/size-gnu-large.s" > "$work/comdat-compat/inputs/size-any-large.s"
	for part in size-clang.c size-gnu.s size-gnu-large.s size-any-large.s; do
		"$clang" --target=x86_64-w64-windows-gnu -c "$work/comdat-compat/inputs/$part" -o "$work/comdat-compat/${part%.*}.obj"
	done
	"$compiler" build "$root/tests/toolchain/fixtures/windows_coff_comdat.meh" --stdlib "$stdlib" \
		--runtime full --static-runtime --static-stdlib -o "$work/comdat-compat/check"
	"$work/comdat-compat/check" "$work/comdat-compat"
	cat > "$work/comdat-compat/main.meh" <<'MEH'
@link windows private exact
extern fn public_a() int32
extern fn public_b() int32
extern fn exact_probe() int32
fn main() int64
{
	if public_a() != 30 or public_b() != 43 or exact_probe() != 30 { ret 1 }
	ret 73
}
MEH
	pure_build "$work/comdat-compat/main.meh" -o "$work/comdat-compat/client.exe"
	run_windows "$work/comdat-compat/client.exe"
	for pair in paddingfirst:73 clangfirst:71; do
		name=${pair%:*}
		expect=${pair#*:}
		cat > "$work/comdat-compat/$name.meh" <<MEH
@link windows $name
extern fn same_size_probe() int32
fn main() int64 { if same_size_probe() == $expect { ret 73 }; ret 1 }
MEH
		pure_build "$work/comdat-compat/$name.meh" -o "$work/comdat-compat/$name.exe"
		run_windows "$work/comdat-compat/$name.exe"
	done

	mkdir "$work/bigobj"
	awk 'BEGIN {
		for (i = 0; i < 65536; ++i) printf ".section .data$%05x,\"dw\"\n", i
	}' > "$work/bigobj/provider.s"
	cat >> "$work/bigobj/provider.s" <<'ASM'
.section .text$large,"xr",discard,large_value
.globl large_value
large_value:
	movl value_record(%rip), %eax
	retq
.section .rdata$large,"dr",associative,large_value
value_record:
	.long 73
ASM
	"$clang" --target=x86_64-pc-windows-msvc -c "$work/bigobj/provider.s" -o "$work/bigobj/provider.obj"
	"$readobj" --file-headers "$work/bigobj/provider.obj" > "$work/bigobj/headers.txt"
	awk '/SectionCount:/ && $2 > 65535 { found=1 } END { exit !found }' "$work/bigobj/headers.txt"
	mkdir "$work/bigobj/inspect"
	cat > "$work/bigobj/inspect/main.meh" <<'MEH'
@inc object
@inc os
fn main() int64
{
	data, e = os.ReadfileBytes(argv[0])
	if e != nil { ret 1 }
	info, parseError = object.Parse(data)
	if parseError != nil or info.format != object.FormatCOFF or len(info.sections) <= 65535 { ret 2 }
	found = false
	for symbol = info.symbols { if symbol.name == "large_value" and symbol.defined { found = true } }
	if !found { ret 3 }
	data[12] = 0
	_, parseError = object.Parse(data)
	_, decodeError = object.DecodeCOFF(data)
	if parseError == nil or decodeError == nil { ret 4 }
	ret 0
}
MEH
	"$compiler" build "$work/bigobj/inspect/main.meh" --stdlib "$stdlib" \
		--runtime full --static-runtime --static-stdlib -o "$work/bigobj/inspect-object"
	"$work/bigobj/inspect-object" "$work/bigobj/provider.obj"
	"$alternate_ar" rcs "$work/bigobj/things.lib" "$work/bigobj/provider.obj"
	"$mld" --pe --dll --export large_value -o "$work/bigobj/large.dll" "$work/bigobj/things.lib"
	cat > "$work/bigobj/main.meh" <<'MEH'
@link windows large
extern fn large_value() int32
fn main() int64 { ret int64(large_value()) }
MEH
	# The assembly is the archive producer, outside the consumer project.
	mkdir "$work/bigobj/client"
	mv "$work/bigobj/main.meh" "$work/bigobj/large.lib" "$work/bigobj/client/"
	pure_build "$work/bigobj/client/main.meh" -o "$work/bigobj/consumer.exe"
	run_windows "$work/bigobj/consumer.exe"

	mkdir -p "$work/many-relocs/check" "$work/many-relocs/client" "$work/many-relocs/encoded"
	cat > "$work/many-relocs/provider.s" <<'ASM'
.text
.globl relocate_count
relocate_count:
	movq pointers+524280(%rip), %rax
	movl (%rax), %eax
	retq
.data
.p2align 3
pointers:
.rept 65536
	.quad target_value
.endr
target_value:
	.long 73
ASM
	"$clang" --target=x86_64-pc-windows-msvc -c "$work/many-relocs/provider.s" -o "$work/many-relocs/provider.obj"
	cat > "$work/many-relocs/check/main.meh" <<'MEH'
@inc binary
@inc object
@inc os
fn main() int64
{
	data, readError = os.ReadfileBytes(argv[0])
	if readError != nil { ret 1 }
	input, decodeError = object.DecodeCOFF(data)
	if decodeError != nil or len(input.sections[1].relocations) != 65536 { ret 2 }
	encoded, encodeError = object.EncodeCOFF(input)
	if encodeError != nil or os.Writefile(argv[1], binary.ToString(encoded)) != nil { ret 3 }
	// The fixture is classic COFF with the .data header at offset 60.
	table, offsetError = binary.U32LE(data, 84)
	if offsetError != nil or binary.PutU32LE(data, table, 65535) != nil { ret 4 }
	_, decodeError = object.DecodeCOFF(data)
	if decodeError == nil { ret 5 }
	if binary.PutU32LE(data, table, 0xffffffff) != nil { ret 6 }
	_, decodeError = object.DecodeCOFF(data)
	if decodeError == nil { ret 7 }
	ret 0
}
MEH
	"$compiler" build "$work/many-relocs/check/main.meh" --stdlib "$stdlib" \
		--runtime full --static-runtime --static-stdlib -o "$work/many-relocs/check-object"
	"$work/many-relocs/check-object" "$work/many-relocs/provider.obj" "$work/many-relocs/encoded.obj"
	"$readobj" --sections "$work/many-relocs/encoded.obj" > "$work/many-relocs/sections.txt"
	grep -Fq 'IMAGE_SCN_LNK_NRELOC_OVFL' "$work/many-relocs/sections.txt"
	"$mld" --pe --dll --export relocate_count -o "$work/many-relocs/pointers.dll" "$work/many-relocs/provider.obj"
	"$mld" --pe --dll --export relocate_count -o "$work/many-relocs/encoded/pointers.dll" "$work/many-relocs/encoded.obj"
	cp "$work/many-relocs/pointers.lib" "$work/many-relocs/client/"
	cat > "$work/many-relocs/client/main.meh" <<'MEH'
@link windows pointers
extern fn relocate_count() int32
fn main() int64 { ret int64(relocate_count()) }
MEH
	pure_build "$work/many-relocs/client/main.meh" -o "$work/many-relocs/consumer.exe"
	run_windows "$work/many-relocs/consumer.exe"
	cp "$work/many-relocs/consumer.exe" "$work/many-relocs/encoded/"
	run_windows "$work/many-relocs/encoded/consumer.exe"

	mkdir "$work/aggregate"
	cp "$root/tests/toolchain/fixtures/windows_aggregate.meh" "$work/aggregate/main.meh"
	"$clang" --target=x86_64-pc-windows-msvc -O1 -c "$root/tests/toolchain/fixtures/windows_aggregate.c" -o "$work/aggregate/provider.obj"
	"$mld" --pe --dll --export record_real --export record_words --export record_odd --export record_mixed --export record_large \
		-o "$work/aggregate/windows_aggregate.dll" "$work/aggregate/provider.obj"
	PATH="$work/deny:$PATH" "$compiler" build "$work/aggregate/main.meh" --stdlib "$stdlib" \
		--target windows/amd64 --runtime full --static-runtime --static-stdlib -o "$work/aggregate/consumer.exe"
	"$readobj" --coff-imports "$work/aggregate/consumer.exe" > "$work/aggregate/imports.txt"
	grep -Fq 'Name: windows_aggregate.dll' "$work/aggregate/imports.txt"
	for name in real words odd mixed large; do grep -Fq "Symbol: record_$name" "$work/aggregate/imports.txt"; done
	run_windows "$work/aggregate/consumer.exe"
	pure_build "$work/aggregate/main.meh" -o "$work/aggregate/runtime-free.exe"
	run_windows "$work/aggregate/runtime-free.exe"

	mkdir "$work/record-exports" "$work/record-exports/provider" "$work/record-exports/caller"
	cp "$root/tests/toolchain/fixtures/windows_record_export/provider.meh" "$work/record-exports/provider/main.meh"
	sed -e 's/"weights"/"records"/g' -e 's/"weights.meh"/"main.meh"/g' \
		-e '/mehk.AddProject/i\
	p.InstallBin("runtime")\
	p.InstallLib("development")
' \
		"$work/provider/mehkfile" > "$work/record-exports/provider/mehkfile"
	pure_build "$work/record-exports/provider" -o "$work/record-exports/records.dll"
	"$compiler" lib abi "$work/record-exports/records.dll" > "$work/record-exports/abi.json"
	grep -Fq '"representation":"c-value"' "$work/record-exports/abi.json"
	grep -Fq '"kind":"struct-inline"' "$work/record-exports/abi.json"
	cp "$root/tests/toolchain/fixtures/windows_record_export/consumer.meh" "$work/record-exports/main.meh"
	pure_build "$work/record-exports/main.meh" -o "$work/record-exports/consumer.exe"
	run_windows "$work/record-exports/consumer.exe"
	sed 's/head:Mixed; tail:int64/tail:int64; head:Mixed/' "$work/record-exports/main.meh" > "$work/record-exports/wrong.meh"
	if pure_build "$work/record-exports/wrong.meh" -o "$work/record-exports/wrong.exe" > "$work/record-exports/wrong.log" 2>&1; then
		printf 'Windows DLL accepted an incompatible record layout\n' >&2
		exit 1
	fi
	grep -Fq 'struct Large has layout hash' "$work/record-exports/wrong.log"
	# Consume only the distributed copies of the DLL, import library and header.
	PATH="$work/deny:$PATH" "$compiler" package "$work/record-exports/provider" --stdlib "$stdlib" \
		--target windows/amd64 --runtime none --format tgz -o "$work/record-exports/records.tgz"
	mkdir "$work/record-exports/archive"
	tar -xzf "$work/record-exports/records.tgz" -C "$work/record-exports/archive"
	release=$work/record-exports/archive/provider
	installed=$work/record-exports/installed
	PATH="$work/deny:$PATH" "$compiler" install "$work/record-exports/provider" --stdlib "$stdlib" \
		--target windows/amd64 --runtime none --prefix "$installed"
	for member in runtime/records.dll runtime/records.lib development/records.h
	do
		cmp "$release/$member" "$installed/$member"
	done
	cp "$work/record-exports/main.meh" "$installed/runtime/probe.meh"
	pure_build "$installed/runtime/probe.meh" -o "$installed/runtime/probe.exe"
	run_windows "$installed/runtime/probe.exe"

	cp "$release/development/records.h" "$release/runtime/records.lib" "$work/record-exports/caller/"
	cp "$root/tests/toolchain/fixtures/windows_record_export/caller.c" "$work/record-exports/caller/check.c"
	cat > "$work/record-exports/caller/main.meh" <<'MEH'
@link windows records
@impl c check_exports "check.c"
extern fn check_exports() int64
fn main() int64 { ret check_exports() }
MEH
	build "$work/record-exports/caller/main.meh" --cc "$clang" --sysroot "$work/sdk" -o "$release/runtime/c-caller.exe"
	run_windows "$release/runtime/c-caller.exe"

	cat > "$work/tls-fixture.c" <<'C'
__declspec(thread) int count = 70;
__declspec(dllexport) int increment_tls(void) { return ++count; }
C
	"$clang" --target=x86_64-pc-windows-msvc -c "$work/tls-fixture.c" -o "$work/tls-fixture.obj"
	"$clang" --target=x86_64-pc-windows-msvc -c "$work/thread/tls.s" -o "$work/tls-directory.obj"
	if "$mld" --pe --dll -o "$work/missing-tls.dll" "$work/tls-fixture.obj" > "$work/missing-tls.log" 2>&1; then
		printf 'Link accepted TLS data without a directory\n' >&2
		exit 1
	fi
	grep -Fq 'static TLS requires a _tls_used directory' "$work/missing-tls.log"
	test ! -e "$work/missing-tls.dll"
	"$mld" --pe --dll -o "$work/tlsfixture.dll" "$work/tls-fixture.obj" "$work/tls-directory.obj"
	"$readobj" --coff-tls-directory --coff-exports "$work/tlsfixture.dll" > "$work/tls-fixture.txt"
	grep -Fq 'TLSDirectory {' "$work/tls-fixture.txt"
	grep -Fq 'Name: increment_tls' "$work/tls-fixture.txt"
	mkdir "$work/tls-consumer"
	cp "$work/tlsfixture.lib" "$work/tls-consumer/"
	cat > "$work/tls-consumer/main.meh" <<'MEH'
@link windows tlsfixture
extern fn increment_tls() int32
fn main() int64
{
	if increment_tls() != 71 or increment_tls() != 72 { ret 1 }
	ret int64(increment_tls())
}
MEH
	pure_build "$work/tls-consumer/main.meh" -o "$work/tls-consumer.exe"
	run_windows "$work/tls-consumer.exe"

	cat > "$work/entry.c" <<'C'
int shared = 70;
const int increment = 3;
int entry(void) { return shared + increment; }
C
	"$clang" --target=x86_64-pc-windows-msvc -c "$work/entry.c" -o "$work/entry.obj"
	"$mld" --pe --entry entry -o "$work/linked.exe" "$work/entry.obj"
	"$readobj" --file-headers "$work/linked.exe" > "$work/linked.txt"
	grep -Fq 'IMAGE_FILE_MACHINE_AMD64' "$work/linked.txt"
	"$mld" --pe --dll --export shared --export entry --export increment -o "$work/linked.dll" "$work/entry.obj"
	test -s "$work/linked.lib"
	"$readobj" --coff-exports "$work/linked.dll" > "$work/linked-dll.txt"
	grep -Fq 'Name: entry' "$work/linked-dll.txt"
	grep -Fq 'Name: shared' "$work/linked-dll.txt"
	grep -Fq 'Name: increment' "$work/linked-dll.txt"
	"$readobj" --file-headers "$work/linked.lib" > "$work/linked-lib.txt"
	test "$(grep -ic 'Type: data' "$work/linked-lib.txt")" -eq 2
	mkdir "$work/data-consumer"
	cp "$work/linked.lib" "$work/data-consumer/"
	cat > "$work/data-consumer/main.meh" <<'MEH'
@link windows linked
@impl c consume "consume.c"
extern fn consume() int64
fn main() int64 { ret consume() }
MEH
	cat > "$work/data-consumer/consume.c" <<'C'
__declspec(dllimport) extern int shared;
__declspec(dllimport) extern const int increment;
int entry(void);
long long consume(void)
{
	if (entry() != 73 || shared != 70 || increment != 3)
		return 1;
	shared += increment;
	return shared;
}
C
	build "$work/data-consumer" --cc "$clang" --sysroot "$work/sdk" -o "$work/data-consumer.exe"
	run_windows "$work/data-consumer.exe"

	cat > "$work/base.c" <<'C'
#pragma comment(linker, "/EXPORT:base_ordinal=base_value,@17,NONAME")
__declspec(dllexport) int base_value(void) { return 30; }
C
	cat > "$work/directives.c" <<'C'
#pragma comment(linker, "/EXPORT:renamed=local_value,@23,NONAME")
#pragma comment(linker, "/EXPORT:hidden=local_value,PRIVATE")
#pragma comment(linker, "/EXPORT:forwarded=base.base_value")
#pragma comment(linker, "/EXPORT:ordinal_forward=base.#17")
#pragma comment(linker, "/INCLUDE:archive_value")
#pragma detect_mismatch("Mode", "Stable value")
__declspec(dllexport) int shared_value = 3;
int local_value(void) { return 10; }
C
	cat > "$work/extra.c" <<'C'
#pragma detect_mismatch("Mode", "Stable value")
__declspec(dllexport) int archive_value(void) { return 0; }
C
	for source in base directives extra; do
		"$clang" --target=x86_64-pc-windows-msvc -c "$work/$source.c" -o "$work/$source.obj"
	done
	ar_tool=$(sh "$root/scripts/llvm-tool.sh" llvm-ar)
	"$ar_tool" rcs "$work/extra.lib" "$work/extra.obj"
	"$mld" --pe --dll -o "$work/base.dll" "$work/base.obj"
	"$mld" --pe --dll --export 'explicit_alias=local_value,@31' -o "$work/directives.dll" "$work/directives.obj" "$work/extra.lib"
	"$readobj" --coff-exports "$work/directives.dll" > "$work/directives.txt"
	grep -Fq 'Ordinal: 23' "$work/directives.txt"
	if grep -Fq 'Name: renamed' "$work/directives.txt"; then exit 1; fi
	grep -Fq 'Name: hidden' "$work/directives.txt"
	grep -Fq 'Name: archive_value' "$work/directives.txt"
	grep -Fq 'Name: explicit_alias' "$work/directives.txt"
	"$readobj" --file-headers "$work/directives.lib" > "$work/directives-lib.txt"
	if grep -Fq '__imp_hidden' "$work/directives-lib.txt"; then exit 1; fi

	mkdir "$work/directive-consumer"
	cp "$work/directives.lib" "$work/directive-consumer/"
	cat > "$work/directive-consumer/main.meh" <<'MEH'
@link windows directives
@impl c consume "consume.c"
extern fn consume() int64
fn main() int64 { ret consume() }
MEH
	cat > "$work/directive-consumer/consume.c" <<'C'
int renamed(void), forwarded(void), ordinal_forward(void), archive_value(void);
__declspec(dllimport) extern int shared_value;
long long consume(void)
{
	return renamed() + forwarded() + ordinal_forward() + archive_value() + shared_value;
}
C
	build "$work/directive-consumer" --cc "$clang" --sysroot "$work/sdk" -o "$work/directive-consumer.exe"
	run_windows "$work/directive-consumer.exe"

	printf '#pragma detect_mismatch("Mode", "Different value")\n' > "$work/mismatch.c"
	"$clang" --target=x86_64-pc-windows-msvc -c "$work/mismatch.c" -o "$work/mismatch.obj"
	cp "$work/directives.dll" "$work/previous.dll"
	cp "$work/directives.lib" "$work/previous.lib"
	if "$mld" --pe --dll -o "$work/directives.dll" "$work/directives.obj" "$work/extra.lib" "$work/mismatch.obj" > "$work/mismatch.log" 2>&1; then
		printf 'Conflicting object directives unexpectedly linked\n' >&2
		exit 1
	fi
	grep -Fq 'conflicting linker directives for Mode' "$work/mismatch.log"
	cmp "$work/previous.dll" "$work/directives.dll"
	cmp "$work/previous.lib" "$work/directives.lib"

	printf 'invalid object' > "$work/bad.obj"
	cp "$work/linked.exe" "$work/previous.exe"
	if "$mld" --pe --entry entry -o "$work/linked.exe" "$work/entry.obj" "$work/bad.obj"; then
		printf 'Malformed COFF unexpectedly linked\n' >&2
		exit 1
	fi
	cmp "$work/previous.exe" "$work/linked.exe"
fi
printf 'ok Windows AMD64 COFF, PE, imports, unwind and scalar calls\n'
if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
	printf 'ok Windows AMD64 executable fixtures ran\n'
else
	printf 'skipped Windows AMD64 execution (set WINDOWS_AMD64_RUNNER to run fixtures)\n'
fi
