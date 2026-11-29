#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: arm64_native_assembly_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
clang=${ELF_TEST_CLANG:-clang}
objdump=${ELF_TEST_OBJDUMP:-llvm-objdump}
readobj=${ELF_TEST_READOBJ:-llvm-readobj}
dwarfdump=${ELF_TEST_DWARFDUMP:-llvm-dwarfdump}
export TMPDIR=${TMPDIR:-/tmp/meh-build}
mkdir -p "$TMPDIR"
tmp=$(mktemp -d "$TMPDIR/meh-arm64-assembly.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'ARM64 assembly artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/source"
cat > "$tmp/source/main.meh" <<'MEH'
@inc nativeasm
@inc os

fn main() int64
{
	if len(argv) != 3 { ret 2 }
	text, e = os.Readfile(argv[0])
	if e != nil { eprintln("{}", e.str()); ret 1 }
	data, assembleError = nativeasm.AssembleARM64(argv[0], text, argv[1] == "darwin", 15 << 16)
	if assembleError != nil { eprintln("{}", assembleError.str()); ret 1 }
	e = os.Writefile(argv[2], str(data))
	if e != nil { eprintln("{}", e.str()); ret 1 }
	ret 0
}
MEH
MEH_BACKEND= MEH_CACHE_DIR="${MEH_CACHE_DIR:-$tmp/cache}" "$compiler" build "$tmp/source/main.meh" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib -o "$tmp/assemble"

cat > "$tmp/fused.s" <<'ASM'
.text
fmadd s0, s1, s2, s3
fmsub d4, d5, d6, d7
fnmadd s8, s9, s10, s11
fnmsub d12, d13, d14, d15
ASM

for platform in darwin linux; do
	triple=aarch64-linux-gnu
	text=.text
	case "$platform" in darwin) triple=arm64-apple-macos15; text=__text ;; esac
	set -- "$tmp/fused.s" "$root"/stdlib/runtime/asm/*"$platform"*arm64.s "$root"/stdlib/os/asm/*"$platform"*arm64.s "$root"/stdlib/crypto/asm/*"$platform"*arm64.s
	if [ "$platform" = darwin ]; then
		set -- "$@" "$root/mehc/asm/execution_darwin_arm64.s"
	else
		set -- "$@" "$root/stdlib/runtime/asm/byte_move_arm64.s"
	fi
	for source do
		"$clang" -target "$triple" -c "$source" -o "$tmp/reference.o"
		"$tmp/assemble" "$source" "$platform" "$tmp/assembled.o"
		for object in "$tmp/reference.o" "$tmp/assembled.o"; do
			"$objdump" -s -j "$text" "$object" > "$object.dump"
			sed -nE 's/^ [0-9a-f]+ (.*)/\1/p' "$object.dump" > "$object.text"
			test -s "$object.text"
		done
		cmp "$tmp/reference.o.text" "$tmp/assembled.o.text" || { printf 'Different instruction bytes in %s\n' "$source" >&2; exit 1; }
	done
done

"$tmp/assemble" "$root/stdlib/runtime/asm/context_linux_arm64.s" linux "$tmp/tls.o"
"$readobj" --relocations --symbols "$tmp/tls.o" > "$tmp/tls.txt"
grep -q 'R_AARCH64_TLSIE_ADR_GOTTPREL_PAGE21.*meh_tls_state' "$tmp/tls.txt"
grep -q 'R_AARCH64_TLSIE_LD64_GOTTPREL_LO12_NC.*meh_tls_state' "$tmp/tls.txt"
"$tmp/assemble" "$root/stdlib/os/asm/signal_darwin_arm64.s" darwin "$tmp/signal.o"
"$dwarfdump" --eh-frame "$tmp/signal.o" > "$tmp/signal.txt"
grep -q 'DW_CFA_def_cfa_offset: +32' "$tmp/signal.txt"
grep -q 'DW_CFA_offset: W30 -8' "$tmp/signal.txt"

cat > "$tmp/unsupported.s" <<'ASM'
.text
.unsupported
ASM
cp "$tmp/signal.o" "$tmp/saved.o"
if "$tmp/assemble" "$tmp/unsupported.s" darwin "$tmp/signal.o" > "$tmp/error" 2>&1; then
	printf 'Accepted an unsupported ARM64 directive\n' >&2
	exit 1
fi
grep -Fq 'unsupported.s:2: unsupported assembly directive' "$tmp/error"
cmp "$tmp/saved.o" "$tmp/signal.o"
