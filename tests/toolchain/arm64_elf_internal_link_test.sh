#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: arm64_elf_internal_link_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
export TMPDIR=${TMPDIR:-/tmp/meh-build}
mkdir -p "$TMPDIR"
tmp=$(mktemp -d "$TMPDIR/meh-arm64-elf-link.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'ARM64 ELF link artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/source"
cat > "$tmp/source/main.meh" <<'MEH'
@asm linux/arm64 "answer.s"
extern fn answer() int64
fn main() int64 { ret answer() }
MEH
cat > "$tmp/source/answer.s" <<'ASM'
.text
.globl answer
.type answer, %function
answer:
	adrp x0, value
	ldr x0, [x0, :lo12:value]
	ret
.size answer, .-answer
.data
.p2align 3
value:
	.quad 42
ASM
export MEH_CACHE_DIR="$tmp/cache"
unset MEH_BACKEND
build() {
	"$compiler" build "$tmp/source/main.meh" --stdlib "$root/stdlib" -T linux/arm64 \
		--runtime none --strip always --linker=mld -o "$tmp/program" "$@"
}
build > "$tmp/build.log" 2>&1 || { cat "$tmp/build.log" >&2; exit 1; }
if [ -n "${ARM64_ELF_TEST_RUNNER:-}" ]; then
	status=0; "$ARM64_ELF_TEST_RUNNER" "$tmp/program" || status=$?
	test "$status" -eq 42
elif [ "$(uname -s):$(uname -m)" = Linux:aarch64 ]; then
	status=0; "$tmp/program" || status=$?
	test "$status" -eq 42
fi
cp "$tmp/program" "$tmp/saved"
sed 's/answer/missing/g' "$tmp/source/answer.s" > "$tmp/missing.s"
cp "$tmp/missing.s" "$tmp/source/answer.s"
if build --force > "$tmp/error" 2>&1; then
	printf 'Linked an undefined ELF symbol\n' >&2
	exit 1
fi
grep -Fq "undefined ELF symbol 'answer'" "$tmp/error"
cmp "$tmp/saved" "$tmp/program"
