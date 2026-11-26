#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: linux_native_image_test.sh COMPILER TARGET [RUNNER]}
target=${2:?target required}
runner=${3:-}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
work=$(mktemp -d "${TMPDIR:-/tmp/meh-build}/meh-linux-image.XXXXXX")
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$work"; else printf 'Linux executable test artefacts: %s\n' "$work" >&2; fi
}
trap cleanup EXIT
mkdir -p "$work/deny/bin" "$work/source"
cat > "$work/deny/bin/blocked" <<'SH'
#!/bin/sh
printf '%s\n' "$0" >> "$MEH_DENIED_TOOL_LOG"
exit 97
SH
chmod +x "$work/deny/bin/blocked"
for name in cc gcc clang clang++ ld ld.lld as ar strip opt llc llvm-as llvm-link llvm-ar llvm-strip; do
	ln -s blocked "$work/deny/bin/$name"
done
cat > "$work/source/main.meh" <<'MEH'
mut Seed:int64 = 17
mut Scratch:int64

fn main() int64
{
	if Scratch != 0 { ret 99 }
	Scratch = Seed + 8
	Seed = Scratch + Seed
	ret Seed
}
MEH
unset MEH_BACKEND
PATH="$work/deny/bin" CC="$work/deny/bin/cc" CXX="$work/deny/bin/clang++" \
	MEH_LLVM_PREFIX="$work/deny" MEH_DENIED_TOOL_LOG="$work/denied.log" MEH_CACHE_DIR="$work/cache" \
	"$compiler" build "$work/source/main.meh" --stdlib "$root/stdlib" --target "$target" \
		--runtime none --strip always -o "$work/programme"
test ! -s "$work/denied.log"
result=0
if [ -n "$runner" ]; then "$runner" "$work/programme" || result=$?
else "$work/programme" || result=$?
fi
test "$result" -eq 42
printf 'Linux %s executable with initialised data and zero-fill passed\n' "$target"

if [ -n "${LINUX_HOSTED_TEST_SYSROOT:-}" ]; then
	MEH_CACHE_DIR="$work/cache" \
		"$compiler" build "$root/tests/toolchain/fixtures/linux_local_exec_tls/main.meh" \
		--stdlib "$root/stdlib" --target "$target" --sysroot "$LINUX_HOSTED_TEST_SYSROOT" \
		--cc "${LINUX_HOSTED_TEST_CC:-clang}" --runtime full --static-runtime --static-stdlib \
		--linker mld -o "$work/tls-programme"
	if [ -n "$runner" ]; then "$runner" "$work/tls-programme"
	else "$work/tls-programme"
	fi
	printf 'Linux %s foreign local-exec TLS and thread isolation passed\n' "$target"
fi
