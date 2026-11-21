#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: darwin_arm64_in_tree_assembly_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
export TMPDIR=${TMPDIR:-/tmp/meh-build}
mkdir -p "$TMPDIR"
tmp=$(mktemp -d "$TMPDIR/meh-arm64-in-tree-assembly.XXXXXX")
tmp=$(CDPATH= cd -- "$tmp" && pwd -P)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'ARM64 in-process build artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
sdk=$(/usr/bin/xcrun --sdk macosx --show-sdk-path)
cp "$compiler" "$tmp/mehc"
# Permit only the test compiler. Absolute paths and alternate tool names
# cannot evade the execution restriction.
cat > "$tmp/deny.sb" <<SBPL
(version 1)
(allow default)
(deny process-exec)
(allow process-exec (literal "$tmp/mehc"))
SBPL
mkdir "$tmp/source"
cat > "$tmp/source/main.meh" <<'MEH'
@asm darwin/arm64 "answer.s"
extern fn answer() int64

fn sendValue(out:chan[int64])
{
	out <- answer()
}

fn main() int64
{
	if len(argv) != 2 or argv[0] != "alpha" or argv[1] != "beta" { ret 9 }
	out = new(chan[int64], 1)
	child = co sendValue(out)
	value = <-out
	wait(child)
	close(out)
	free(out)
	ret value - 42
}
MEH
cat > "$tmp/source/answer.s" <<'ASM'
.text
.globl _answer
_answer:
.cfi_startproc
	mov x0, #42
	ret
.cfi_endproc
.subsections_via_symbols
ASM
export MEH_CACHE_DIR="$tmp/cache"
unset MEH_BACKEND
build() {
	/usr/bin/sandbox-exec -f "$tmp/deny.sb" "$tmp/mehc" build "$tmp/source/main.meh" \
		--stdlib "$root/stdlib" --target darwin/arm64 --runtime full --static-runtime --static-stdlib \
		--sysroot "$sdk" --linker=mld -o "$tmp/program" "$@"
}
build > "$tmp/build.log" 2>&1 || { cat "$tmp/build.log" >&2; exit 1; }
"$tmp/program" alpha beta
/usr/bin/codesign --verify "$tmp/program"
/usr/bin/dyld_info -validate_only "$tmp/program"
cp "$tmp/program" "$tmp/saved"
printf '\t.unsupported\n' >> "$tmp/source/answer.s"
if build --force > "$tmp/error" 2>&1; then
	printf 'Build accepted unsupported assembly\n' >&2
	exit 1
fi
grep -Fq 'answer.s:9: unsupported assembly directive' "$tmp/error"
cmp "$tmp/saved" "$tmp/program"
