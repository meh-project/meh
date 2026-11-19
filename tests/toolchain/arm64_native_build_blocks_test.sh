#!/bin/sh
set -eu
compiler=${1:?usage: arm64_native_build_blocks_test.sh COMPILER STDLIB TARGET CC LINKER [SYSROOT]}
stdlib=${2:?standard library required}
target=${3:?native target triple required}
cc=${4:?native C driver required}
linker=${5:?native linker required}
sysroot=${6:-/}
case "$(uname -s):$(uname -m)" in
	Linux:aarch64|Linux:arm64) host=linux; cross=freebsd; cross_target=aarch64-unknown-freebsd ;;
	FreeBSD:aarch64|FreeBSD:arm64) host=freebsd; cross=linux; cross_target=aarch64-unknown-linux-gnu ;;
	*) printf 'Requires a Linux or FreeBSD ARM64 host\n' >&2; exit 77 ;;
esac
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-arm64-build-blocks.XXXXXX")
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$work"; else printf 'ARM64 build-block artefacts: %s\n' "$work" >&2; fi
}
trap cleanup EXIT
mkdir -p "$work/deny/bin" "$work/local" "$work/cross"
cat > "$work/deny/bin/blocked" <<'SH'
#!/bin/sh
printf '%s\n' "$0" >> "$MEH_DENIED_TOOL_LOG"
exit 97
SH
chmod +x "$work/deny/bin/blocked"
for name in opt llc llvm-as llvm-link llvm-extract llvm-ar; do ln -s blocked "$work/deny/bin/$name"; done
export CC="$cc" MEH_BACKEND=arm64-elf MEH_LLVM_PREFIX="$work/deny" MEH_CACHE_DIR="$work/cache"
export MEH_DENIED_TOOL_LOG="$work/denied.log" MEH_EXPECTED_BLOCK_OS="$cross"
export PATH="$work/deny/bin:$PATH"
cat > "$work/local/main.meh" <<'MEH'
@build
{
	println("ACTUAL=" + build.OS() + "/" + build.Arch())
}
fn main() { println(build.ACTUAL()) }
MEH
cat > "$work/cross/main.meh" <<'MEH'
@inc os
@build
{
	if build.OS() == os.Envstr("MEH_EXPECTED_BLOCK_OS", "") and build.Arch() == "arm64"
	{
		println("TARGET=correct")
	}
	else { println("incorrect block target metadata") }
}
fn main() { unknownBuildBoundaryProbe() }
MEH
build() {
	"$compiler" build "$1" --target "$2" --linker "$3" --stdlib "$stdlib" --sysroot "$sysroot" --cc "$cc" \
		--runtime full --static-runtime --static-stdlib --strip never --force -o "$work/programme"
}
if ! build "$work/local/main.meh" "$target" "$linker" > "$work/native.log" 2>&1; then
	cat "$work/native.log" >&2
	exit 1
fi
"$work/programme" > "$work/stdout"
grep -Fx "$host/arm64" "$work/stdout"
if build "$work/cross/main.meh" "$cross_target" "$work/missing-target-linker" > "$work/cross.log" 2>&1 ||
	! grep -Fq 'unknownBuildBoundaryProbe' "$work/cross.log" ||
	grep -Eq '@build block failed|@build output must' "$work/cross.log"; then
	cat "$work/cross.log" >&2
	exit 1
fi
test ! -s "$MEH_DENIED_TOOL_LOG"
if MEH_BACKEND=llvm build "$work/local/main.meh" "$target" "$linker" > "$work/llvm.log" 2>&1 ||
	! grep -Eq '/(opt|llc)$' "$MEH_DENIED_TOOL_LOG"; then
	cat "$work/llvm.log" >&2
	exit 1
fi
printf 'Native ARM64 host blocks preserved cross-target metadata and explicit LLVM selection\n'
