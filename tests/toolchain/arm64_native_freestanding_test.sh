#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: arm64_native_freestanding_test.sh COMPILER}
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-arm64-native-elf.XXXXXX")
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$work"; else printf 'ARM64 ELF test artefacts: %s\n' "$work" >&2; fi
}
trap cleanup EXIT
clang=$(sh "$root/scripts/llvm-tool.sh" clang "${ARM64_FREESTANDING_CC:-}" aarch64-none-elf)
linker=$(sh "$root/scripts/llvm-tool.sh" ld.lld "${ARM64_FREESTANDING_LD:-}" aarch64-none-elf)
mkdir -p "$work/deny/bin" "$work/ennui" "$work/bare/storage" "$work/globals" "$work/assets" "$work/svc"
cat > "$work/deny/bin/blocked" <<'SH'
#!/bin/sh
printf '%s\n' "$0" >> "$MEH_DENIED_TOOL_LOG"
exit 97
SH
chmod +x "$work/deny/bin/blocked"
for name in opt llc llvm-as llvm-link llvm-extract; do ln -s blocked "$work/deny/bin/$name"; done
ln -s "$clang" "$work/deny/bin/clang"
export MEH_LLVM_PREFIX="$work/deny" MEH_DENIED_TOOL_LOG="$work/denied.log" MEH_CACHE_DIR="$work/cache"
export MEH_BACKEND=arm64-elf
run() { if ! "$@" > "$work/command.log" 2>&1; then cat "$work/command.log" >&2; exit 1; fi; }
cat > "$work/ennui/main.meh" <<'MEH'
fn sum(x:int64) int64
{
	if x == 39 { ret x + 3 }
	ret 0
}
fn Entry() int64
{
	ret sum(39) + sum(40)
}
MEH
{
	printf '%s\n' '@asm none/arm64 "start.S"'
	printf '%s\n' '@asm none/arm64 "policy/lse.S"'
	cat <<'GLOBALS'
@inc ./storage
mut saved:int64
mut seen:bool

fn Tiny(seed:int64) int64
{
	value=seed
	for i:int64=0; i<2; i+=3 { value^=i }
	ret value+i
}

fn Wide(seed:int64,a:int64,b:int64,c:int64,d:int64) int64
{
	value=seed
	for i:int64=7; i>=3; i-=3 { value+=(a+b)+(c+d) }
	ret value
}

@unsafe
fn Entry() int64
{
	if saved != 0 or seen { ret -1 }
	rawDmb()
	Value:int64 = 1
	storage.Value += Value
	rawDsb()
	saved = storage.Value
	seen = true
	rawIsb()
	if !seen { ret -2 }
	if Tiny(saved)!=45 or Wide(1,2,3,4,5)!=29 { ret -3 }
	ret saved
}
GLOBALS
} > "$work/bare/main.meh"
cat > "$work/bare/storage/main.meh" <<'MEH'
@mod storage
const base:int64 = 40
mut Value:int64 = base + 1
MEH
cat > "$work/bare/start.S" <<'ASM'
.section .text._start,"ax",%progbits
.p2align 2
.globl _start
.type _start,%function
_start:
	mov x3, #0x41000000
	mov sp, x3
	adrp x3, vectors
	add x3, x3, :lo12:vectors
	msr vbar_el1, x3
	isb
	bl mehfn.Entry
	cmp x0, #42
	cset x2, ne
	adr x1, result
	str x2, [x1, #8]
	mov x0, #0x20
	hlt #0xf000
	b .
.p2align 3
result:
	.quad 0x20026
	.quad 1
.section .text.vectors,"ax",%progbits
.balign 2048
vectors:
	b supervisor
	.space 508
	b supervisor
	.space 1532
supervisor:
	mrs x9, esr_el1
	lsr x9, x9, #26
	cmp x9, #0x15
	b.ne supervisor_failure
	cmp x8, #7
	b.ne supervisor_failure
	cmp x0, #11
	b.ne supervisor_failure
	cmp x1, #12
	b.ne supervisor_failure
	cmp x2, #13
	b.ne supervisor_failure
	cmp x3, #14
	b.ne supervisor_failure
	mov x0, #42
	mov x3, #29
	eret
supervisor_failure:
	mov x0, #1
	mov x3, #0
	eret
ASM
mkdir "$work/bare/policy"
cat > "$work/bare/policy/lse.S" <<'ASM'
// This section is never entered. Assembling it checks that the CPU policy
// reaches auxiliary assembly without requiring LSE on the QEMU test CPU.
.section .text.cpu_policy,"ax",%progbits
	cas x0, x1, [x2]
ASM
sed 's/0x200000/0x40080000/' "$root/tests/toolchain/fixtures/freestanding/kernel.ld" > "$work/bare/kernel.ld"
run env "$compiler" build "$work/bare/main.meh" --stdlib "$root/stdlib" --target none/arm64 --freestanding \
	--cpu cortex-a76 --runtime none --format elf --linker "$linker" --linker-script "$work/bare/kernel.ld" -o "$work/bare/kernel"
nm=$(sh "$root/scripts/llvm-tool.sh" llvm-nm "" aarch64-none-elf)
"$nm" "$work/bare/kernel.elf" > "$work/bare/release.names"
grep -Eq '[[:space:]]T _start$' "$work/bare/release.names"
if grep -Eq '[[:space:]]supervisor_failure$' "$work/bare/release.names"; then exit 1; fi
objdump=$(sh "$root/scripts/llvm-tool.sh" llvm-objdump "" aarch64-none-elf)
"$objdump" -d "$work/bare/kernel.elf" > "$work/bare/disassembly"
grep -Eq '[[:space:]]dmb[[:space:]]+sy' "$work/bare/disassembly"
grep -Eq '[[:space:]]dsb[[:space:]]+sy' "$work/bare/disassembly"
grep -Eq '[[:space:]]isb([[:space:]]|$)' "$work/bare/disassembly"
run "$compiler" build "$work/bare/main.meh" --stdlib "$root/stdlib" --target none/arm64 --freestanding \
	--cpu cortex-a76 --runtime none --format elf --linker "$linker" --linker-script "$work/bare/kernel.ld" --strip never -o "$work/bare/full"
"$nm" "$work/bare/full.elf" > "$work/bare/full.names"
grep -Eq '[[:space:]]supervisor_failure$' "$work/bare/full.names"
for mode in none size; do
	run "$compiler" build "$work/bare/main.meh" --stdlib "$root/stdlib" --target none/arm64 --freestanding \
		--cpu cortex-a76 --runtime none --format elf --linker "$linker" --linker-script "$work/bare/kernel.ld" \
		--opt "$mode" --strip never -o "$work/bare/$mode"
	image="$work/bare/$mode.elf"
	"$objdump" --disassemble-symbols=mehfn.Tiny "$image" > "$work/bare/tiny.disassembly"
	grep -Fq '<mehfn.Tiny>:' "$work/bare/tiny.disassembly"
	if [ "$mode" = size ]; then
		if grep -Eq '[[:space:]]b[[:space:]]' "$work/bare/tiny.disassembly"; then exit 1; fi
	else
		grep -Eq '[[:space:]]b[[:space:]]' "$work/bare/tiny.disassembly"
	fi
	"$objdump" --disassemble-symbols=mehfn.Wide "$image" > "$work/bare/wide.disassembly"
	grep -Eq '[[:space:]]b[[:space:]]' "$work/bare/wide.disassembly"
done

# The runtime-free Linux and FreeBSD paths use the same scalar functions and
# data, with a target-specific process entry and ELF OS ABI.
mkdir "$work/hosted"
cat > "$work/hosted/foreign.S" <<'ASM'
.text
.globl foreign_bool
.type foreign_bool,%function
foreign_bool:
	orr x0, x0, #0x100
	ret
.globl foreign_sum
.type foreign_sum,%function
foreign_sum:
	cmp x0, #9
	b.ne 1f
	cmp x1, #2
	b.ne 1f
	cmp x2, #3
	b.ne 1f
	cmp x3, #4
	b.ne 1f
	cmp x4, #5
	b.ne 1f
	cmp x5, #6
	b.ne 1f
	cmp x6, #7
	b.ne 1f
	cmp x7, #33
	b.ne 1f
	add x0, x0, x7
	ret
1:
	mov x0, #0
	ret
.globl foreign_i8
.type foreign_i8,%function
foreign_i8:
	sxtb w0, w0
	cmn w0, #7
	b.ne 2f
	mov x0, #0x181
	ret
2:
	mov x0, #0
	ret
.globl foreign_u16
.type foreign_u16,%function
foreign_u16:
	mov x0, #0x1ffff
	ret
.globl foreign_i32
.type foreign_i32,%function
foreign_i32:
	mov x0, #0x180000000
	ret
ASM
cat > "$work/hosted/body.in" <<'MEH'
extern fn foreign_bool(value:bool) bool
extern fn foreign_sum(a:int64, b:int64, c:int64, d:int64, e:int64, f:int64, g:int64, h:int64) int64
extern fn foreign_i8(value:int8) int8
extern fn foreign_u16() uint16
extern fn foreign_i32() int32

mut value:int64 = 39
mut small:int8 = -7
mut medium:uint16
mut large:uint32 = 0x80000000

fn bump(step:int64) int64 { value += step; ret value }
fn change(value:uint8) uint8
{
	ret value + uint8(2)
}

fn wide(value:uint8) uint64 { ret uint64(value) }

fn Check() int64
{
	if foreign_bool(false) or !foreign_bool(true) { ret -1 }
	if foreign_sum(9, 2, 3, 4, 5, 6, 7, 33) != 42 { ret -2 }
	if int64(foreign_i8(small)) != -127 { ret -3 }
	medium = foreign_u16()
	if uint64(medium) != 65535 { ret -4 }
	medium += uint16(2)
	if uint64(medium) != 1 { ret -5 }
	if int64(foreign_i32()) != -2147483648 or uint64(large) != 2147483648 { ret -6 }
	if uint64(change(uint8(255))) != 1 { ret -7 }
	if uint64(~medium) != uint64(-2) or uint16(~medium) != uint16(65534) or int64(-small) != 7 { ret -8 }
	if wide(uint8(255) + uint8(2)) != 257 { ret -9 }
	ret bump(3)
}
MEH
{
	printf '%s\n' '@asm linux/arm64 "foreign.S"' '@asm freebsd/arm64 "foreign.S"'
	cat "$work/hosted/body.in"
	printf '%s\n' 'fn main() int64 { ret Check() }'
} > "$work/hosted/main.meh"
cp "$work/bare/start.S" "$work/hosted/start.S"
{
	printf '%s\n' '@asm none/arm64 "foreign.S"' '@asm none/arm64 "start.S"'
	cat "$work/hosted/body.in"
	printf '%s\n' 'fn Entry() int64 { ret Check() }'
} > "$work/hosted/bare.meh"
run "$compiler" build "$work/hosted/bare.meh" --stdlib "$root/stdlib" --target none/arm64 --freestanding \
	--runtime none --format elf --linker "$linker" --linker-script "$work/bare/kernel.ld" -o "$work/hosted/bare"
for platform in linux freebsd; do
	run "$compiler" build "$work/hosted/main.meh" --stdlib "$root/stdlib" \
		--target "$platform/arm64" --runtime none --linker "$linker" -o "$work/hosted/$platform"
done
minimal="$root/tests/toolchain/fixtures/arm64_elf_minimal"
for platform in linux freebsd; do
	run "$compiler" build "$minimal/main.meh" --stdlib "$root/stdlib" --opt=balanced \
		--target "$platform/arm64" --runtime minimal --linker "$linker" --linker-script "$minimal/layout.ld" \
		-o "$work/hosted/$platform-minimal"
done
sed 's/\. += 0x4000;/\. += 0;/' "$minimal/layout.ld" > "$work/hosted/empty-heap.ld"
if "$compiler" build "$minimal/main.meh" --stdlib "$root/stdlib" --target linux/arm64 \
	--runtime minimal --linker "$linker" --linker-script "$work/hosted/empty-heap.ld" \
	-o "$work/hosted/rejected-minimal" > "$work/reject.log" 2>&1; then
	echo 'Unmapped minimal heap accepted' >&2; exit 1
fi
grep -F 'minimal ARM64 ELF heap must be' "$work/reject.log"
test ! -e "$work/hosted/rejected-minimal"
ruby - "$work/hosted" <<'RUBY_ELF'
dir = ARGV.fetch(0)
{ 'linux' => [0, 93], 'freebsd' => [9, 1] }.each do |name, (abi, syscall)|
  image = File.binread(File.join(dir, name))
  abort "wrong #{name} executable format" unless image.start_with?("\x7fELF".b) &&
    image.byteslice(4, 4).bytes == [2, 1, 1, abi] && image.byteslice(16, 4).unpack('v2') == [2, 183]
  entry, offset = image.byteslice(24, 16).unpack('Q<2')
  size, count = image.byteslice(54, 4).unpack('v2')
  headers = count.times.map { |i| image.byteslice(offset + i * size, 56).unpack('V2Q<6') }
  abort "unexpected dynamic segment in #{name}" if headers.any? { |h| [2, 3].include?(h[0]) }
  load = headers.find { |type, flags, _, address, _, bytes| type == 1 && flags == 5 && entry >= address && entry + 16 <= address + bytes }
  abort "missing executable entry in #{name}" unless load
  start = image.byteslice(load[2] + entry - load[3], 16).unpack('V4')
  abort "wrong process entry in #{name}" unless start[0] == 0xd280001d &&
    start[1] & 0xfc000000 == 0x94000000 && start[2] == (0xd2800008 | syscall << 5) && start[3] == 0xd4000001
end
RUBY_ELF

# Ennui needs neither an assembler nor a system linker for the same scalar code.
rm "$work/deny/bin/clang"
for name in clang clang++ ld.lld llvm-objcopy; do ln -s blocked "$work/deny/bin/$name"; done
cat > "$work/hosted/floats.meh" <<'MEH'
mut stored:float32 = 16777217.0

fn scale(bias:int64, value:float64) float64
{
	ret value * 2.0 + float64(bias)
}

fn main() int64
{
	if float64(stored) != 16777217.0 { ret 1 }
	if float64(float32(stored)) != 16777216.0 { ret 2 }
	stored = 4.25
	if scale(2, float64(stored)) != 10.5 { ret 3 }
	ret int64(scale(2, 20.0))
}
MEH
for platform in linux freebsd; do
	run "$compiler" build "$work/hosted/floats.meh" --stdlib "$root/stdlib" --opt=balanced \
		--target "$platform/arm64" --runtime none --linker "$linker" -o "$work/hosted/$platform-floats"
done
for format in pooka encl encl3; do
	run env "$compiler" build "$work/ennui/main.meh" --stdlib "$root/stdlib" --target ennui/arm64 \
		--runtime none --format "$format" -o "$work/ennui/$format"
done
test "$(head -c4 "$work/ennui/pooka.pook")" = POOK
test "$(head -c4 "$work/ennui/encl.encl")" = ENCL
mkdir "$work/repeat"
cp "$work/ennui/main.meh" "$work/repeat/"
for format in pooka encl encl3; do
	run env MEH_CACHE_DIR="$work/repeat/cache" "$compiler" build "$work/repeat/main.meh" \
		--stdlib "$root/stdlib" --target ennui/arm64 --runtime none --format "$format" -o "$work/repeat/$format"
	suffix=encl; [ "$format" != pooka ] || suffix=pook
	cmp "$work/ennui/$format.$suffix" "$work/repeat/$format.$suffix"
done
sed '1,2d' "$work/bare/main.meh" > "$work/globals/main.meh"
cp -R "$work/bare/storage" "$work/globals/"
run "$compiler" build "$work/globals/main.meh" --stdlib "$root/stdlib" --target ennui/arm64 \
	--runtime none --format encl3 -o "$work/globals/encl3"
printf '\377\200\000\052\231\000\000\000' > "$work/assets/constant.bin"
: > "$work/assets/empty.bin"
cat > "$work/assets/main.meh" <<'MEH'
@embed compression "none"
@embed "constant.bin"
@embed "empty.bin"

fn offset() int64 { ret 3 }

mut cacheOrder:uint64

fn cacheOperand(value:uint64, digit:uint64) uint64
{
	cacheOrder = cacheOrder * 10 + digit
	ret value
}

@unsafe
fn Entry() int64
{
	if rawEmbeddedSize("constant.bin") != 8 or rawEmbeddedSize("empty.bin") != 0 { ret -3 }
	address = rawEmbeddedAddress("constant.bin")
	// Cache maintenance must preserve operand evaluation and system-register
	// reads and writes must use the correct register and direction.
	flags = rawReadSysReg("nzcv")
	rawWriteSysReg("nzcv", flags)
	if rawReadSysReg("cntfrq_el0") == 0 { ret -6 }
	rawCacheClean(cacheOperand(address, 1), cacheOperand(8, 2))
	if cacheOrder != 12 { ret -7 }
	rawCacheInvalidate(address, uint64(8))
	rawCacheCleanInvalidate(address, uint64(8))
	rawAsm("dsb ishst")
	rawAsm("ic iallu")
	rawAsm("dsb ish")
	rawIsb()
	if rawLoad8(address, 0) != 255 or rawLoadVolatile16(address, 0) != 0x80ff { ret -4 }
	if rawLoadVolatile32(address, 0) != 0x2a0080ff or rawLoadU64(address, 0) != 0x992a0080ff { ret -5 }
	ret int64(rawLoadVolatile8(address, offset()))
}
MEH
run "$compiler" build "$work/assets/main.meh" --stdlib "$root/stdlib" --target ennui/arm64 \
	--runtime none --format encl3 -o "$work/assets/encl3"
cat > "$work/svc/main.meh" <<'MEH'
mut order:uint64
mut received:uint64

fn arg(value:uint64) uint64
{
	order = order * 10 + value
	ret value + 10
}

@unsafe
fn Entry() int64
{
	received, status = rawSvc(uint64(7), arg(1), arg(2), arg(3), arg(4))
	if order != 1234 or received != 42 or status != 29 { ret -6 }
	_, status = rawSvc(uint64(7), uint64(11), uint64(12), uint64(13), uint64(14))
	if status != 29 { ret -7 }
	value, _ = rawSvc(uint64(7), uint64(11), uint64(12), uint64(13), uint64(14))
	_, _ = rawSvc(uint64(7), uint64(11), uint64(12), uint64(13), uint64(14))
	ret int64(value)
}
MEH
run "$compiler" build "$work/svc/main.meh" --stdlib "$root/stdlib" --target ennui/arm64 \
	--runtime none --format encl3 -o "$work/svc/encl3"
fixture="$root/tests/toolchain/fixtures/ennui_native"
mkdir "$work/multi" "$work/legacy" "$work/managed" "$work/veneer" "$work/converter"
cp "$fixture/runtime.meh" "$fixture/managed.meh" "$work/managed/"
build_ennui() {
	run "$compiler" build "$@" --stdlib "$root/stdlib" --target ennui/arm64 --runtime none --opt=balanced
}
build_ennui "$fixture/results.meh" --format encl -o "$work/legacy/encl"
build_ennui "$fixture/results.meh" --format encl3 -o "$work/multi/encl3"
build_ennui "$work/managed/managed.meh" --entry mehfn.ManagedEntry --format encl3 -o "$work/managed/encl3"
mkdir "$work/repeat/managed"
cp "$fixture/runtime.meh" "$fixture/managed.meh" "$work/repeat/managed/"
build_ennui "$work/repeat/managed/managed.meh" --entry mehfn.ManagedEntry --format encl3 -o "$work/repeat/managed/encl3"
cmp "$work/managed/encl3.encl" "$work/repeat/managed/encl3.encl"
build_ennui "$fixture/veneer.meh" --format pooka -o "$work/veneer/program"
build_ennui "$fixture/veneer.meh" --format pooka -o "$work/repeat/veneer"
cmp "$work/veneer/program.pook" "$work/repeat/veneer.pook"
for format in encl encl3; do
	if [ "$format" = encl ]; then saved="$work/legacy/encl.encl"; else saved="$work/multi/encl3.encl"; fi
	cp "$saved" "$work/keep.encl"
	if "$compiler" build "$fixture/veneer.meh" --stdlib "$root/stdlib" --runtime none --target ennui/arm64 \
		--format "$format" -F -o "$work/keep" >"$work/reject.log" 2>&1; then
		echo 'Unresolved veneer accepted' >&2; exit 1
	fi
	grep -F "unresolved symbol 'veneer'" "$work/reject.log"
	cmp "$saved" "$work/keep.encl"
	build_ennui "$fixture/results.meh" --format "$format" -o "$work/repeat/results-$format"
	cmp "$saved" "$work/repeat/results-$format.encl"
done
cp "$root/mehc/pooka_elf.meh" "$work/converter/"
cp "$fixture/convert.meh" "$work/converter/main.meh"
run env -u MEH_LLVM_PREFIX "$compiler" build "$work/converter" --stdlib "$root/stdlib" \
	--static-runtime --static-stdlib -o "$work/elf-to-pooka"
run env -u MEH_LLVM_PREFIX "$compiler" build "$root/tools/mld/main.meh" --stdlib "$root/stdlib" \
	--static-runtime --static-stdlib -o "$work/mld"
run "$clang" --target=aarch64-none-elf -c "$fixture/veneer.S" -o "$work/veneer/veneer.o"
run "$work/elf-to-pooka" "$work/veneer/veneer.o" "$work/veneer/veneer.pook"
run "$work/mld" --format encl3 --entry mehfn.Entry --abi 2 --build-id veneer -o "$work/veneer/encl3.encl" \
	"$work/veneer/program.pook" "$work/veneer/veneer.pook"

# Link an assembly entry through Meh and back out to a second assembly object.
# Keep external assembly and LLVM code generation blocked for these builds.
mkdir "$work/assembly"
{
	printf '%s\n' '@asm none/arm64 "entry.S"' '@asm none/arm64 "veneer.S"'
	cat "$fixture/veneer.meh"
} > "$work/assembly/main.meh"
cp "$fixture/veneer.S" "$work/assembly/veneer.S"
cat > "$work/assembly/entry.S" <<'ASM'
.text
.globl bootEntry
.type bootEntry,%function
bootEntry:
	b mehfn.Entry
	cas x0, x1, [x2]
ASM
for format in pooka encl encl3; do
	build_ennui "$work/assembly/main.meh" --entry bootEntry --cpu cortex-a76 --format "$format" -o "$work/assembly/$format"
done
identity=$(shasum -a 256 "$work/assembly/pooka.pook" | awk '{print $1}')
run "$work/mld" --format encl3 --entry bootEntry --abi 2 --build-id "$identity" -o "$work/assembly/linked.encl" "$work/assembly/pooka.pook"
cmp "$work/assembly/linked.encl" "$work/assembly/encl3.encl"
cat > "$work/assembly/mehkfile" <<'MEH'
@inc mehk

fn targets()
{
	p = mehk.Project("test/ennui-pooka")
	k = p.Binary("declared")
	k.Source("main.meh")
	k.CompileFlags("release", "-mcpu=cortex-a76")
	k.Kernel("", "bootEntry", "pooka")
	mehk.AddProject(p)
}
MEH
run "$compiler" build "$work/assembly" --stdlib "$root/stdlib" --opt=balanced
cmp "$work/assembly/declared.pook" "$work/assembly/pooka.pook"
if "$compiler" build "$work/assembly" --stdlib "$root/stdlib" --cpu generic --override > "$work/reject.log" 2>&1; then
	echo 'Generic CPU accepted a Cortex-A76 assembly asset' >&2; exit 1
fi
grep -F 'entry.S:6: arm64: CAS requires FeatureLSE' "$work/reject.log"
cmp "$work/assembly/declared.pook" "$work/assembly/pooka.pook"
cp "$work/assembly/pooka.pook" "$work/assembly/saved.pook"
printf '\tthis_is_not_an_instruction\n' >> "$work/assembly/entry.S"
if "$compiler" build "$work/assembly/main.meh" --stdlib "$root/stdlib" --target ennui/arm64 --runtime none \
	--entry bootEntry --cpu cortex-a76 --format pooka -F -o "$work/assembly/pooka" > "$work/reject.log" 2>&1; then
	echo 'Invalid POOKA assembly accepted' >&2; exit 1
fi
grep -F 'this_is_not_an_instruction' "$work/reject.log"

mkdir -p "$work/qualified/provider"
cat > "$work/qualified/main.meh" <<'MEH'
@mod application
@asm none/arm64 "start.S"
@inc ./entry
@inc ./provider/bindings
fn Entry() int64 { ret provider.Add(provider.Value()) }
MEH
cat > "$work/qualified/entry.meh" <<'MEH'
@mod main
fn Entry() int64 { ret application.Entry() }
MEH
cat > "$work/qualified/provider/bindings.meh" <<'MEH'
@mod provider
@asm none/arm64 "value.S"
@impl asm none/arm64 Add "add.S"
extern fn Value() int64
extern fn Add(n:int64) int64
MEH
cat > "$work/qualified/provider/value.S" <<'ASM'
.text
.globl Value
.type Value,%function
Value:
	mov x0, #40
	ret
ASM
cat > "$work/qualified/provider/add.S" <<'ASM'
.text
.globl Add
.type Add,%function
Add:
	add x0, x0, #2
	ret
ASM
cp "$work/bare/start.S" "$work/qualified/"
for invocation in relative absolute; do
	source=main.meh
	if [ "$invocation" = absolute ]; then source="$work/qualified/main.meh"; fi
	(cd "$work/qualified" && build_ennui "$source" --entry _start --format pooka -o "$work/qualified/$invocation")
	(cd "$work/qualified" && run "$compiler" build "$source" --stdlib "$root/stdlib" --target none/arm64 \
		--freestanding --runtime none --linker "$linker" --linker-script "$work/bare/kernel.ld" \
		--format elf --opt=balanced -o "$work/qualified/$invocation")
done
cmp "$work/qualified/relative.pook" "$work/qualified/absolute.pook"
cmp "$work/qualified/relative.elf" "$work/qualified/absolute.elf"
build_ennui "$work/qualified/main.meh" --entry _start --format encl3 -o "$work/qualified/linked"

cat > "$work/qualified/unsupported.meh" <<'MEH'
@unsafe
fn Entry()
{
	rawAsm("nop")
}
MEH
if "$compiler" build "$work/qualified/unsupported.meh" --stdlib "$root/stdlib" --runtime none --target ennui/arm64 \
	--format pooka -o "$work/qualified/unsupported" > "$work/reject.log" 2>&1; then
	echo 'Unsupported inline instruction accepted' >&2; exit 1
fi
grep -F "unsupported.meh:4: unsupported native ARM64 rawAsm instruction 'nop'" "$work/reject.log"
cmp "$work/assembly/saved.pook" "$work/assembly/pooka.pook"

ruby - "$work/ennui" "$work/globals" "$work/assets" "$work/svc" \
	"$work/multi" "$work/managed" "$work/veneer" "$work/legacy" "$work/assembly" <<'RUBY_ENCL'
ARGV.each do |dir|
  kind = File.basename(dir)
  if kind == 'legacy'
    image = File.binread(File.join(dir, 'encl.encl'))
    abort 'Invalid legacy ENCL' unless image.start_with?("ENCL\x01\x00\x20\x00")
    entry, length = image[12, 8].unpack('V2')
    abort 'Invalid legacy ENCL entry' unless length == image.bytesize - 32 && entry % 4 == 0 && entry < length
    File.binwrite(File.join(dir, 'code.bin'), image[32, length])
    File.write(File.join(dir, 'code.S'), ".text\n.globl mehfn.Entry\n.set mehfn.Entry, code + #{entry}\ncode:\n.incbin \"code.bin\"\n")
    next
  end
  data = File.binread(File.join(dir, 'encl3.encl'))
  abort 'Invalid ENCL image' unless data[0, 8] == 'ENCL' + [data.bytesize - 8].pack('V')
  parts = {}
  at = 8
  while at < data.bytesize
    name, size = data[at, 8].unpack('a4V')
    payload = data[at + 8, size]
    abort 'Invalid ENCL chunk' if parts.key?(name) || payload.nil? || payload.bytesize != size
    parts[name] = payload
    at += 8 + size + (size & 1)
  end
  keys = %w[HEAD BUID CODE]
  keys += ['DATA', 'BSS '] if kind == 'globals'
  keys << 'BSS ' if %w[assets svc].include?(kind)
  keys += ['DATA', 'BSS ', 'FIXU'] if kind == 'managed'
  abort 'Invalid ENCL chunks' unless parts.keys == keys
  version, abi, isa, flags, entry = parts.fetch('HEAD').unpack('V5')
  code = parts.fetch('CODE')
  abort 'Invalid ENCL entry' unless [version, abi, isa, flags] == [3, 2, 1, 0] && entry % 4 == 0 && entry < code.bytesize
  if kind == 'assets'
    asset = File.binread(File.join(dir, 'constant.bin'))
    abort 'Missing read-only embedded bytes' unless code.include?(asset)
  end
  File.binwrite(File.join(dir, 'code.bin'), code)
  assembly = <<~ASM
    .text
    .balign 4096
    .globl mehfn.Entry
    .set mehfn.Entry, code + #{entry}
    code:
    .incbin "code.bin"
  ASM
  if kind == 'globals'
    abort 'Invalid ENCL initialised data' unless parts.fetch('DATA') == [41].pack('Q<')
    abort 'Invalid ENCL zero-fill storage' unless parts.fetch('BSS ') == [9].pack('V')
    File.binwrite(File.join(dir, 'data.bin'), parts.fetch('DATA'))
    assembly += ".balign 4096\n.incbin \"data.bin\"\n.zero 9\n"
  elsif %w[assets svc].include?(kind)
    size = kind == 'assets' ? 8 : 16
    abort 'Invalid test zero-fill storage' unless parts.fetch('BSS ') == [size].pack('V')
    assembly += ".balign 4096\n.zero #{size}\n"
  elsif kind == 'managed'
    data = parts.fetch('DATA')
    File.binwrite(File.join(dir, 'data.bin'), data)
    assembly += ".balign 4096\nwritable:\n"
    start = 0
    parts.fetch('FIXU').unpack('V*').each_slice(4).sort_by(&:first).each do |destination, segment, offset, reserved|
      abort 'Invalid ENCL data fixup' unless destination >= start && destination + 8 <= data.bytesize &&
        [0, 1].include?(segment) && reserved.zero?
      assembly += ".incbin \"data.bin\", #{start}, #{destination - start}\n" if destination > start
      base = segment.zero? ? 'code' : 'writable'
      assembly += ".quad #{base} + #{offset}\n"
      start = destination + 8
    end
    assembly += ".incbin \"data.bin\", #{start}, #{data.bytesize - start}\n" if start < data.bytesize
    assembly += ".zero #{parts.fetch('BSS ').unpack1('V')}\n"
  end
  File.write(File.join(dir, 'code.S'), assembly)
end
RUBY_ENCL

cp "$work/ennui/encl3.encl" "$work/ennui/saved.encl"
cat > "$work/ennui/main.meh" <<'MEH'
mut invalid:[]int64 = [1, 2]
fn Entry() int64 { ret len(invalid) }
MEH
if "$compiler" build "$work/ennui/main.meh" --stdlib "$root/stdlib" --target ennui/arm64 \
	--runtime none --format encl3 --force -o "$work/ennui/encl3" > "$work/reject.log" 2>&1; then
	echo 'Constructor array accepted' >&2; exit 1
fi
grep -F 'global initialisation requires a constructor array' "$work/reject.log"
cmp "$work/ennui/encl3.encl" "$work/ennui/saved.encl"
test ! -s "$MEH_DENIED_TOOL_LOG"

case "$(uname -sm)" in
	'Linux aarch64'|'Linux arm64') native_platform=linux ;;
	'FreeBSD aarch64'|'FreeBSD arm64') native_platform=freebsd ;;
	*) native_platform= ;;
esac
if [ -n "$native_platform" ]; then
	for suffix in '' -floats -minimal; do
		result=0
		"$work/hosted/$native_platform$suffix" || result=$?
		if [ "$result" != 42 ]; then
			printf 'Native ARM64 %s%s returned %s (expected 42)\n' "$native_platform" "$suffix" "$result" >&2
			exit 1
		fi
	done
fi

if command -v qemu-system-aarch64 >/dev/null 2>&1; then
	timeout=$(command -v gtimeout || command -v timeout)
	for format in ennui globals assets svc multi veneer managed legacy assembly; do
		(cd "$work/$format" && run "$clang" --target=aarch64-none-elf -c code.S -o code.o)
	done
	run "$clang" --target=aarch64-none-elf -c "$work/bare/start.S" -o "$work/bare/start.o"
	for format in ennui globals assets svc multi veneer managed legacy assembly; do
		run "$linker" -T "$work/bare/kernel.ld" -o "$work/$format/boot.elf" "$work/bare/start.o" "$work/$format/code.o"
	done
	for image in "$work/bare/kernel.elf" "$work/bare/size.elf" "$work/qualified/relative.elf" "$work/hosted/bare.elf" "$work/ennui/boot.elf" "$work/globals/boot.elf" "$work/assets/boot.elf" "$work/svc/boot.elf" \
		"$work/multi/boot.elf" "$work/veneer/boot.elf" "$work/managed/boot.elf" "$work/legacy/boot.elf" "$work/assembly/boot.elf"; do
		run "$timeout" -k 5 20 qemu-system-aarch64 -machine virt -accel tcg -cpu cortex-a53 -m 128M \
			-nographic -nodefaults -semihosting-config enable=on,target=native -kernel "$image"
	done
	echo 'Native ARM64 ELF and Ennui CODE entered through their linked symbols under QEMU'
else
	echo 'Native ARM64 ELF and Ennui formats built (QEMU execution unavailable)'
fi
