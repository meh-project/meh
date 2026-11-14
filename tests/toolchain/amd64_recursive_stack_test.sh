#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: amd64_recursive_stack_test.sh COMPILER [STDLIB]}
stdlib=${2:-$root/stdlib}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-amd64-recursive-stack.XXXXXX")
cleanup() {
	rc=$?
	if [ "$rc" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$work";
	else printf 'Recursive stack artefacts: %s\n' "$work" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run() { if ! "$@" > "$work/command.log" 2>&1; then cat "$work/command.log" >&2; exit 1; fi; }
fixture="$root/tests/toolchain/fixtures/morestack_migration"
: > "$work/mehkfile"
cp "$fixture/recursive.meh" "$work/main.meh"
mkdir "$work/deny"
cat > "$work/deny/blocked" <<'SH'
#!/bin/sh
printf '%s\n' "$0" >> "$MEH_DENIED_TOOL_LOG"
exit 97
SH
chmod +x "$work/deny/blocked"
for tool in opt llc llvm-as llvm-link clang clang++ ld ld.lld; do ln -s blocked "$work/deny/$tool"; done
export MEH_DENIED_TOOL_LOG="$work/blocked.log" MEH_CACHE_DIR="$work/cache"
# Compile only the foreign assembly fixture with platform tools. The native
# compiler runs with every LLVM/assembler/linker tool denied below.
cat "$fixture/recursive_probe.s" > "$work/support.s"
awk '
	$0 == "meh_morestack:" { found=1; print ".text\n.globl meh_morestack" }
	found && /^\.globl / { exit }
	found { print }
	END { if (!found) exit 1 }
' "$stdlib/runtime/asm/context_linux_x86_64.s" >> "$work/support.s"
printf '\n.section .note.GNU-stack,"",@progbits\n' >> "$work/support.s"
run "${AMD64_RAW_CLANG:-clang}" --target=x86_64-unknown-linux-gnu -c "$work/support.s" -o "$work/support.o"
driver() {
	if [ -n "${AMD64_RAW_RUNNER:-}" ]; then run "$AMD64_RAW_RUNNER" "$1" "$2";
	else run "${CC:-cc}" -std=c11 -O2 -Wall -Wextra -Werror "$2" "$1" -o "$work/check"; run "$work/check"; fi
}
for pipeline in legacy local registers; do
	mkdir "$work/$pipeline"
	run env PATH="$work/deny:$PATH" MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 MEH_AMD64_PIPELINE="$pipeline" \
		"$compiler" build "$work/main.meh" --stdlib "$stdlib" --target linux/amd64 --runtime full --force -o "$work/$pipeline/recursion.o"
	run "${AMD64_FREESTANDING_LD:-ld.lld}" -r "$work/$pipeline/recursion.o" "$work/support.o" -o "$work/$pipeline/combined.o"
	driver "$work/$pipeline/combined.o" "$fixture/recursive_policy.c"
	printf 'PASS native recursive stack: %s\n' "$pipeline"
done
mkdir "$work/reject"
while IFS= read -r source; do
	printf '%s\n' "$source" > "$work/reject/main.meh"
	if env PATH="$work/deny:$PATH" MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 \
		"$compiler" build "$work/reject/main.meh" --stdlib "$stdlib" --target linux/amd64 --runtime full --force \
		-o "$work/rejected.o" > "$work/rejection.log" 2>&1; then
		printf 'Unsupported recursive frame was accepted\n' >&2; exit 1
	fi
	if ! grep -F 'recursive calls require runtime stack growth' "$work/rejection.log" > /dev/null || [ -e "$work/rejected.o" ]; then
		cat "$work/rejection.log" >&2; exit 1
	fi
done <<'MEH'
class Box { value:int64 } fn Recursive(n:int64) int64 { box=new Box; if n<=0 { ret box.value }; ret Recursive(n-1) }
struct Record { value:int64 } fn Recursive(n:int64) int64 { value=new Record{value:n}; if n<=0 { ret value.value }; ret Recursive(n-1) }
extern fn Foreign(n:int64) int64 fn Recursive(n:int64) int64 { if n<=0 { ret Foreign(n) }; ret Recursive(n-1) }
MEH
# A frame that can exhaust the callee-entry margin needs a check before its
# reserved homes. Keep that combination rejected until the prefix supports it.
awk 'BEGIN {
	printf "fn Recursive(n:int64";
	for (i=0; i<96; i++) printf ",a%d:int64",i;
	printf ") int64 { if n<=0 { ret a0 }; ret Recursive(n-1";
	for (i=0; i<96; i++) printf ",a%d",i;
	print ") }";
}' > "$work/reject/main.meh"
if env PATH="$work/deny:$PATH" MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 \
	"$compiler" build "$work/reject/main.meh" --stdlib "$stdlib" --target linux/amd64 --runtime full --force \
	-o "$work/rejected.o" > "$work/rejection.log" 2>&1; then
	printf 'Oversized recursive frame was accepted\n' >&2; exit 1
fi
if ! grep -F 'recursive calls require runtime stack growth' "$work/rejection.log" > /dev/null || [ -e "$work/rejected.o" ]; then
	cat "$work/rejection.log" >&2; exit 1
fi
[ ! -s "$work/blocked.log" ] || { cat "$work/blocked.log" >&2; exit 1; }
# Keep the ordinary LLVM numeric/ABI oracle independent of native stack checks.
if [ -n "${AMD64_RAW_OPT:-}" ] && [ -n "${AMD64_RAW_LLC:-}" ]; then
	mkdir "$work/project"
	cp "$root"/mehc/*.meh "$work/project/"
	cp -R "$root/mehc/compiler" "$root/mehc/script" "$root/mehc/asm" "$work/project/"
	cp "$root/tests/toolchain/fixtures/amd64_strings/reference.meh" "$work/project/main.meh"
	run "$compiler" build "$work/project" --stdlib "$stdlib" --static-runtime --static-stdlib --force -o "$work/reference"
	run "$work/reference" "$work/main.meh" "$stdlib" "$work/reference.ll"
	run "$AMD64_RAW_OPT" --passes=internalize,globaldce,verify \
		--internalize-public-api-list=mehfn.Recur,mehfn.BitRecur,mehfn.MutualA "$work/reference.ll" -o "$work/reference.bc"
	printf '#define LLVM_CONTROL 1\n#define PREFIX "mehfn."\n' > "$work/reference.c"
	cat "$fixture/recursive_policy.c" >> "$work/reference.c"
	for level in 0 2; do
		passes=verify; if [ "$level" = 2 ]; then passes='default<O2>,verify'; fi
		run "$AMD64_RAW_OPT" "--passes=$passes" "$work/reference.bc" -o "$work/optimised.bc"
		run "$AMD64_RAW_LLC" -O"$level" -filetype=obj -relocation-model=pic "$work/optimised.bc" -o "$work/reference.o"
		driver "$work/reference.o" "$work/reference.c"
	done
fi
printf 'Native amd64 recursive scalar frames: direct/mutual recursion, numeric ABI and repeated migration pass\n'
