#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: darwin_arm64_in_tree_assembly_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
architecture=${2:-arm64}
case "$architecture" in
	arm64) [ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0 ;;
	amd64)
		[ "$(uname -s)" = Darwin ] || exit 0
		/usr/bin/arch -x86_64 /usr/bin/true || exit 0
		;;
	*) exit 2 ;;
esac
export TMPDIR=${TMPDIR:-/tmp/meh-build}
mkdir -p "$TMPDIR"
tmp=$(mktemp -d "$TMPDIR/meh-$architecture-in-tree-assembly.XXXXXX")
tmp=$(CDPATH= cd -- "$tmp" && pwd -P)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf '%s in-process build artefacts: %s\n' "$architecture" "$tmp" >&2; fi; }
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
if /usr/bin/sandbox-exec -f "$tmp/deny.sb" /usr/bin/true > "$tmp/control.log" 2>&1; then
	printf 'Sandbox permitted a denied executable\n' >&2
	exit 1
fi
mkdir "$tmp/source"
printf '@asm darwin/%s "answer.s"\n' "$architecture" > "$tmp/source/main.meh"
if [ "$architecture" = amd64 ]; then
	cat >> "$tmp/source/main.meh" <<'MEH'
extern fn answer() int64

fn main() int64
{
	if len(argv) != 2 or argv[0] != "alpha" or argv[1] != "beta" { ret 9 }
	ret answer() - 42
}
MEH
else
	cat >> "$tmp/source/main.meh" <<'MEH'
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
fi
if [ "$architecture" = amd64 ]; then
cat > "$tmp/source/answer.s" <<'ASM'
.text
.globl _answer
_answer:
.cfi_startproc
	movl $40, %eax
	cmpq $0, answer_data(%rip)
	jne 1f
	addl $2, %eax
1:
	retq
.cfi_endproc
.data
.p2align 3
answer_data:
	.quad 0
.subsections_via_symbols
ASM
else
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
fi
export MEH_CACHE_DIR="$tmp/cache"
unset MEH_BACKEND
build() {
	/usr/bin/sandbox-exec -f "$tmp/deny.sb" "$tmp/mehc" build "$tmp/source/main.meh" \
		--stdlib "$root/stdlib" --target "darwin/$architecture" --runtime full --static-runtime --static-stdlib \
		--sysroot "$sdk" -o "$tmp/program" "$@"
}
build --linker=mld > "$tmp/build.log" 2>&1 || { cat "$tmp/build.log" >&2; exit 1; }
"$tmp/program" alpha beta
/usr/bin/codesign --verify "$tmp/program"
/usr/bin/dyld_info -validate_only "$tmp/program"
build --force > "$tmp/default.log" 2>&1 || { cat "$tmp/default.log" >&2; exit 1; }
"$tmp/program" alpha beta
/usr/bin/codesign --verify "$tmp/program"
/usr/bin/dyld_info -validate_only "$tmp/program"
cp "$tmp/program" "$tmp/saved"
line=$(wc -l < "$tmp/source/answer.s")
printf '\t.unsupported\n' >> "$tmp/source/answer.s"
if build --force --linker=mld > "$tmp/error" 2>&1; then
	printf 'Build accepted unsupported assembly\n' >&2
	exit 1
fi
grep -Fq "answer.s:$((line + 1)): unsupported assembly directive" "$tmp/error"
cmp "$tmp/saved" "$tmp/program"
