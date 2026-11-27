#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=$(realpath "${1:?usage: cortex_a76_test.sh COMPILER}")
fixture="$root/tests/toolchain/fixtures/cortex_a76"
work=$(mktemp -d "${TMPDIR:-/tmp/meh-build}/meh-cortex-a76.XXXXXX")
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$work"; else printf 'Cortex-A76 test artefacts: %s\n' "$work" >&2; fi
}
trap cleanup EXIT
export MEH_CACHE_DIR="$work/cache"
unset MEH_BACKEND
mc=$(sh "$root/scripts/llvm-tool.sh" llvm-mc "${ASSEMBLY_MC:-}")
ar=$(sh "$root/scripts/llvm-tool.sh" llvm-ar "${ASSEMBLY_AR:-}")
objcopy=$(sh "$root/scripts/llvm-tool.sh" llvm-objcopy)
readobj=$(sh "$root/scripts/llvm-tool.sh" llvm-readobj)
dwarf=$(sh "$root/scripts/llvm-tool.sh" llvm-dwarfdump)
"$mc" --version | grep -Eq '23\.1\.6([[:space:]]|$)'
target=linux/arm64
triple=aarch64-linux-musl

build() {
	printf '@mod cortex_a76_probe\n@asm %s "probe.s"\nfn Control() int64 { ret 42 }\n' "$target" > "$work/main.meh"
	"$compiler" build "$work/main.meh" --force --stdlib "$root/stdlib" --runtime none \
		--target "$target" --linker mld --cpu "${1:-cortex-a76}" -o "$work/probe.a" > "$work/build.log" 2>&1
}

compare_text() {
	name=$1
	cp "$fixture/$name.s" "$work/probe.s"
	build || { cat "$work/build.log" >&2; return 1; }
	member=$("$ar" t "$work/probe.a" | awk '/^mehc-lib-native-.*\.o$/ { print; exit }')
	[ -n "$member" ]
	"$ar" p "$work/probe.a" "$member" > "$work/$name-meh.o"
	"$mc" -triple="$triple" -mcpu=cortex-a76 -filetype=obj "$work/probe.s" -o "$work/$name-llvm.o"
	for producer in meh llvm; do
		"$objcopy" --dump-section ".text=$work/$name-$producer.bin" "$work/$name-$producer.o"
	done
	cmp "$work/$name-meh.bin" "$work/$name-llvm.bin"
}
compare_text features
compare_text simd
"$compiler" build "$fixture/simd_roundtrip.meh" --stdlib "$root/stdlib" --static-runtime --static-stdlib \
	-o "$work/roundtrip" > "$work/roundtrip.log" 2>&1 || { cat "$work/roundtrip.log" >&2; exit 1; }
"$work/roundtrip" "$work/simd-llvm.bin" > "$work/roundtrip.s"
"$mc" -triple="$triple" -filetype=obj "$work/roundtrip.s" -o "$work/roundtrip.o"
"$objcopy" --dump-section ".text=$work/roundtrip.bin" "$work/roundtrip.o"
cmp "$work/simd-llvm.bin" "$work/roundtrip.bin"

compare_text prefalign
for producer in meh llvm; do
	object="$work/prefalign-$producer.o"
	"$readobj" --sections --symbols --relocations "$object" > "$work/metadata"
	awk -f "$fixture/../assembly_acceptance/metadata.awk" "$work/metadata" |
		grep -E '^(section \.text |symbol (short_body|capped_body|relaxing_body) |relocation \.rela\.text )' |
		LC_ALL=C sort > "$work/$producer.metadata"
	"$dwarf" --eh-frame --debug-line "$object" > "$work/dwarf"
	# CIE ownership and encoding choices can differ. Compare the relocated
	# FDE ranges, interpreted CFA rows and decoded line table rows.
	awk '/ FDE / { sub(/^.* pc=/, "pc="); print }
		/^  0x[0-9a-f]+: CFA=/ { print }
		/^0x[0-9a-f]+[[:space:]]+[0-9]/ { print $1, $2, $3, $4, $5, $6, $NF }' "$work/dwarf" > "$work/$producer.dwarf"
done
diff -u "$work/llvm.metadata" "$work/meh.metadata"
diff -u "$work/llvm.dwarf" "$work/meh.dwarf"

reject() {
	cpu=$1 line=$2 diagnostic=$3
	rm -f "$work/probe.a"
	if build "$cpu"; then printf 'Unexpected acceptance of %s\n' "$diagnostic" >&2; exit 1; fi
	[ ! -e "$work/probe.a" ]
	grep -F "probe.s:$line:" "$work/build.log" | grep -F "$diagnostic"
}

for row in 'CRC:crc32b w0, w1, w2' 'LSE:ldaddal x0, x1, [x2]' \
	'Crypto:aese v0.16b, v1.16b' 'Crypto:aesmc v0.16b, v1.16b' 'Crypto:pmull v0.1q, v1.1d, v2.1d'; do
	printf '.text\n%s\n' "${row#*:}" > "$work/probe.s"
	reject generic 2 "Feature${row%%:*}"
	printf '.text\n.arch armv8-a\n%s\n' "${row#*:}" > "$work/probe.s"
	reject cortex-a76 3 "Feature${row%%:*}"
done
printf '.text\nptrue p0.b\n' > "$work/probe.s"
reject cortex-a76 2 "unsupported ARM64 instruction 'ptrue'"
for row in 'arrangement:sshll2 v0.8h, v1.8b, #0' 'second source:uzp1 v0.4h, v1.4h, v2.8h' \
	'consecutive:ld2 {v0.8b, v2.8b}, [x0]' 'same arrangement:ld3 {v0.8h, v1.8h, v2.16b}, [x0]' \
	'count:ld4 {v0.8b, v1.8b}, [x0]' 'byte count:ld4 {v0.8b-v3.8b}, [x0], #64' \
	'post-index register:ld2 {v0.8b, v1.8b}, [x0], xzr' 'post-index register:ld2 {v0.8b, v1.8b}, [x0], w1' \
	'base address:ld2 {v0.8b, v1.8b}, [x0]!' ; do
	printf '.text\n%s\n' "${row#*:}" > "$work/probe.s"
	reject cortex-a76 2 "${row%%:*}"
done
printf '.text\n.prefalign 4, .Lmissing, nop\nret\n' > "$work/probe.s"
reject cortex-a76 2 'missing .prefalign end symbol'
printf '.text\n.Lend:\n.prefalign 4, .Lend, nop\nret\n' > "$work/probe.s"
reject cortex-a76 3 'is before the directive'
printf '.text\n.prefalign 4, .Lend, nop\nret\n.data\n.Lend:\n' > "$work/probe.s"
reject cortex-a76 2 'must be in the current section'
target=linux/amd64
if build; then printf 'Cortex-A76 accepted for AMD64\n' >&2; exit 1; fi
grep -F "CPU 'cortex-a76' requires an ARM64 target" "$work/build.log"
printf 'Cortex-A76 feature policy, SIMD and preferred alignment reference comparisons pass\n'
