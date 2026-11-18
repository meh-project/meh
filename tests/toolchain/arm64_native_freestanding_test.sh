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
mkdir -p "$work/deny/bin" "$work/ennui" "$work/bare"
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
	cat "$work/ennui/main.meh"
} > "$work/bare/main.meh"
cat > "$work/bare/start.S" <<'ASM'
.section .text._start,"ax",%progbits
.p2align 2
.globl _start
.type _start,%function
_start:
	mov x3, #0x41000000
	mov sp, x3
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
ASM
sed 's/0x200000/0x40080000/' "$root/tests/toolchain/fixtures/freestanding/kernel.ld" > "$work/bare/kernel.ld"
run "$compiler" build "$work/bare/main.meh" --stdlib "$root/stdlib" --target none/arm64 --freestanding \
	--runtime none --format elf --linker "$linker" --linker-script "$work/bare/kernel.ld" -o "$work/bare/kernel"

# Ennui needs neither an assembler nor a system linker for the same scalar code.
rm "$work/deny/bin/clang"
for name in clang clang++ ld.lld llvm-objcopy; do ln -s blocked "$work/deny/bin/$name"; done
for format in pooka encl encl3; do
	run "$compiler" build "$work/ennui/main.meh" --stdlib "$root/stdlib" --target ennui/arm64 \
		--runtime none --format "$format" -o "$work/ennui/$format"
done
test "$(head -c4 "$work/ennui/pooka.pook")" = POOK
test "$(head -c4 "$work/ennui/encl.encl")" = ENCL
ruby - "$work/ennui" <<'RUBY'
dir = ARGV.fetch(0)
data = File.binread(File.join(dir, 'encl3.encl'))
abort 'Invalid ENCL image' unless data[0, 4] == 'ENCL' && data[4, 4].unpack1('V') == data.bytesize - 8
parts = {}
at = 8
while at < data.bytesize
  name = data[at, 4]
  size = data[at + 4, 4].unpack1('V')
  abort 'Invalid ENCL chunk' if parts.key?(name) || size > data.bytesize - at - 8
  parts[name] = data[at + 8, size]
  at += 8 + size + (size & 1)
end
abort 'Invalid ENCL chunks' unless parts.keys == %w[HEAD BUID CODE]
version, abi, isa, flags, entry = parts.fetch('HEAD').unpack('V5')
code = parts.fetch('CODE')
abort 'Invalid ENCL entry' unless [version, abi, isa, flags] == [3, 2, 1, 0] && entry % 4 == 0 && entry < code.bytesize
File.binwrite(File.join(dir, 'code.bin'), code)
File.write(File.join(dir, 'code.S'), ".text\n.p2align 2\n.globl mehfn.Entry\n.set mehfn.Entry, code + #{entry}\ncode:\n.incbin \"code.bin\"\n")
RUBY

cp "$work/ennui/encl3.encl" "$work/ennui/saved.encl"
cat > "$work/ennui/main.meh" <<'MEH'
fn Entry() []byte { ret bytes(1) }
MEH
if "$compiler" build "$work/ennui/main.meh" --stdlib "$root/stdlib" --target ennui/arm64 \
	--runtime none --format encl3 --force -o "$work/ennui/encl3" > "$work/reject.log" 2>&1; then
	echo 'Unsupported native value signature compiled' >&2; exit 1
fi
grep -F 'unsupported freestanding scalar signature' "$work/reject.log"
cmp "$work/ennui/encl3.encl" "$work/ennui/saved.encl"
test ! -s "$MEH_DENIED_TOOL_LOG"

if command -v qemu-system-aarch64 >/dev/null 2>&1; then
	timeout=$(command -v gtimeout || command -v timeout)
	(cd "$work/ennui" && run "$clang" --target=aarch64-none-elf -c code.S -o code.o)
	run "$clang" --target=aarch64-none-elf -c "$work/bare/start.S" -o "$work/bare/start.o"
	run "$linker" -T "$work/bare/kernel.ld" -o "$work/ennui/boot.elf" "$work/bare/start.o" "$work/ennui/code.o"
	for image in "$work/bare/kernel.elf" "$work/ennui/boot.elf"; do
		run "$timeout" -k 5 20 qemu-system-aarch64 -machine virt -accel tcg -cpu cortex-a53 -m 128M \
			-nographic -nodefaults -semihosting-config enable=on,target=native -kernel "$image"
	done
	echo 'Native ARM64 ELF and Ennui CODE entered through their linked symbols under QEMU'
else
	echo 'Native ARM64 ELF and Ennui formats built (QEMU execution unavailable)'
fi
