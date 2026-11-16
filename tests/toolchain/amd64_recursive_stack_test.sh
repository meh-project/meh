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
driver_source="$fixture/recursive_policy.c"
rooted=${AMD64_ROOTED_RECURSION:-0}
if [ "$rooted" = 1 ]; then
	cat "$fixture/borrowed.meh" >> "$work/main.meh"
	ruby "$fixture/native_roots.rb" "$stdlib" "$work"
	cat "$work/root_layout.h" "$fixture/recursive_policy.c" > "$work/driver.c"
	driver_source="$work/driver.c"
fi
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
: > "$work/support.s"
if [ "$rooted" = 1 ]; then printf '.set FRAME_ROOTS_CONTROL,1\n' >> "$work/support.s"; fi
cat "$fixture/recursive_probe.s" >> "$work/support.s"
awk '
	$0 == "meh_morestack:" { found=1; print ".text\n.globl meh_morestack" }
	found && /^\.globl / { exit }
	found { print }
	END { if (!found) exit 1 }
' "$stdlib/runtime/asm/context_linux_x86_64.s" >> "$work/support.s"
if [ "$rooted" = 1 ]; then
	awk '
		$0 == "meh_relocate_address:" { found=1; print ".text\n.globl meh_relocate_address" }
		found && /^\.globl / { exit }
		found { print }
		END { if (!found) exit 1 }
	' "$stdlib/runtime/asm/context_linux_x86_64.s" >> "$work/support.s"
	for name in Push Pop; do
		printf '\n.globl mehfn.coroRoots%s\nmehfn.coroRoots%s:\n jmp rootabi.Root%s\n' "$name" "$name" "$name" >> "$work/support.s"
	done
fi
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
	if [ "$rooted" = 1 ]; then
		run env PATH="$work/deny:$PATH" MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 MEH_AMD64_PIPELINE="$pipeline" \
			"$compiler" build "$work/rootabi/main.meh" --stdlib "$stdlib" --target linux/amd64 --runtime full --force -o "$work/$pipeline/rootabi.o"
		run "${AMD64_FREESTANDING_LD:-ld.lld}" -r "$work/$pipeline/recursion.o" "$work/$pipeline/rootabi.o" "$work/support.o" -o "$work/$pipeline/combined.o"
	else
		run "${AMD64_FREESTANDING_LD:-ld.lld}" -r "$work/$pipeline/recursion.o" "$work/support.o" -o "$work/$pipeline/combined.o"
	fi
	driver "$work/$pipeline/combined.o" "$driver_source"
	printf 'PASS native recursive stack: %s\n' "$pipeline"
	if [ "$rooted" = 1 ] && [ "$pipeline" = legacy ]; then
		# A missing registration must be observable after the old image is
		# poisoned. Compile/link failures and timeouts are not this control.
		sed -e 's/jmp rootabi.RootPush/ret/' -e 's/jmp rootabi.RootPop/ret/' "$work/support.s" > "$work/no-roots.s"
		run "${AMD64_RAW_CLANG:-clang}" --target=x86_64-unknown-linux-gnu -c "$work/no-roots.s" -o "$work/no-roots-support.o"
		run "${AMD64_FREESTANDING_LD:-ld.lld}" -r "$work/$pipeline/recursion.o" "$work/$pipeline/rootabi.o" "$work/no-roots-support.o" -o "$work/no-roots.o"
		rc=0
		if [ -n "${AMD64_RAW_RUNNER:-}" ]; then
			"$AMD64_RAW_RUNNER" "$work/no-roots.o" "$driver_source" > "$work/no-roots.log" 2>&1 || rc=$?
		else
			run "${CC:-cc}" -std=c11 -O2 -Wall -Wextra -Werror "$driver_source" "$work/no-roots.o" -o "$work/no-roots"
			"$work/no-roots" > "$work/no-roots.log" 2>&1 || rc=$?
		fi
		case "$rc" in 134|139) ;; *) cat "$work/no-roots.log" >&2; printf 'Missing roots were not detected\n' >&2; exit 1 ;; esac
	fi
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
class Box { value:int64 } @unsafe fn Recursive(n:int64) int64 { box=new Box; if n<=0 { ret box.value }; ret Recursive(n-1) }
struct Record { value:int64 } fn Recursive(n:int64) int64 { value=new Record{value:n}; if n<=0 { ret value.value }; ret Recursive(n-1) }
extern fn Foreign(n:int64) int64 fn Recursive(n:int64) int64 { if n<=0 { ret Foreign(n) }; ret Recursive(n-1) }
extern fn Foreign(p:uint64) uint64 @unsafe fn Recursive(n:int64,address:uint64) uint64 { p=rawLoadPtr(address,0); if n<=0 { ret Foreign(p) }; ret Recursive(n-1,address) }
MEH
if [ "$rooted" = 1 ]; then
	while IFS= read -r source; do
		printf '%s\n' "$source" > "$work/reject/main.meh"
		if env PATH="$work/deny:$PATH" MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 \
			"$compiler" build "$work/reject/main.meh" --stdlib "$stdlib" --target linux/amd64 --runtime full --force \
			-o "$work/rejected.o" > "$work/rejection.log" 2>&1; then
			printf 'Unsupported managed recursive frame was accepted\n' >&2; exit 1
		fi
		if ! grep -F 'recursive calls require runtime stack growth' "$work/rejection.log" > /dev/null || [ -e "$work/rejected.o" ]; then
			cat "$work/rejection.log" >&2; exit 1
		fi
	done <<'MEH'
class Data { value:int64 } fn Recursive(n:int64,node:borrow[Data]) int64 { alias=node; if n<=0 { ret alias.value }; ret Recursive(n-1,node) }
class Data { value:int64 } fn Recursive(n:int64,node:borrow[Data]) int64 { alias:borrow[Data]=node; if n<=0 { ret alias.value }; ret Recursive(n-1,alias)+alias.value }
class Data { text:string } fn Recursive(n:int64,node:borrow[Data]) int64 { if n<=0 { ret len(node.text) }; ret Recursive(n-1,node) }
class Data { value:int64 } @unsafe fn Recursive(n:int64,node:borrow[Data]) int64 { if n<=0 { ret node.value }; ret Recursive(n-1,node) }
MEH
	# The original homes fit the entry margin, but their precise root table
	# does not. Reject that enlarged frame before writing an object.
	awk 'BEGIN {
		printf "class Data { value:int64 } fn Recursive(n:int64";
		for (i=0; i<24; i++) printf ",p%d:borrow[Data]",i;
		printf ") int64 { if n<=0 { ret p0.value }; ret Recursive(n-1";
		for (i=0; i<24; i++) printf ",p%d",i;
		print ") }";
	}' > "$work/reject/main.meh"
	if env PATH="$work/deny:$PATH" MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 \
		"$compiler" build "$work/reject/main.meh" --stdlib "$stdlib" --target linux/amd64 --runtime full --force \
		-o "$work/rejected.o" > "$work/rejection.log" 2>&1; then
		printf 'Oversized root table was accepted\n' >&2; exit 1
	fi
	if ! grep -F 'recursive frame roots exceed the entry margin' "$work/rejection.log" > /dev/null || [ -e "$work/rejected.o" ]; then
		cat "$work/rejection.log" >&2; exit 1
	fi
fi
# A large scalar frame must migrate before reserving its homes. Keep 96
# locals live across recursion and reuse the mixed-argument/migration policy.
if [ "$rooted" != 1 ]; then
	mkdir "$work/large"
	run ruby "$fixture/large_scalar_source.rb" "$fixture/recursive.meh" "$fixture/recursive_policy.c" "$work/large"
	for pipeline in legacy local registers; do
		mkdir "$work/large/$pipeline"
		run env PATH="$work/deny:$PATH" LLVM_OPT="$work/deny/opt" LLVM_LLC="$work/deny/llc" LLVM_AS="$work/deny/llvm-as" LLVM_LINK="$work/deny/llvm-link" MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 MEH_AMD64_PIPELINE="$pipeline" \
			"$compiler" build "$work/large/main.meh" --stdlib "$stdlib" --target linux/amd64 --runtime full --force -o "$work/large/$pipeline/recursion.o"
		run "${AMD64_FREESTANDING_LD:-ld.lld}" -r "$work/large/$pipeline/recursion.o" "$work/support.o" -o "$work/large/$pipeline/combined.o"
		driver "$work/large/$pipeline/combined.o" "$work/large/driver.c"
		printf 'PASS large recursive scalar frame: %s\n' "$pipeline"
	done
	if [ -n "${AMD64_RAW_OPT:-}" ] && [ -n "${AMD64_RAW_LLC:-}" ]; then
		run env MEH_BACKEND=llvm "$compiler" emit-ir "$work/large/main.meh" --stdlib "$stdlib" --freestanding --runtime none --target linux/amd64 --force -o "$work/large/reference.ll"
		run "$AMD64_RAW_OPT" --passes=internalize,globaldce,verify --internalize-public-api-list=mehfn.Recur,mehfn.BitRecur,mehfn.MutualA,mehfn.LargeParams "$work/large/reference.ll" -o "$work/large/reference.bc"
		printf '#define LLVM_CONTROL 1\n#define PREFIX "mehfn."\n' > "$work/large/reference.c"
		cat "$work/large/driver.c" >> "$work/large/reference.c"
		for level in 0 2; do
			passes=verify; if [ "$level" = 2 ]; then passes='default<O2>,verify'; fi
			run "$AMD64_RAW_OPT" "--passes=$passes" "$work/large/reference.bc" -o "$work/large/optimised.bc"
			run "$AMD64_RAW_LLC" -O"$level" -filetype=obj -relocation-model=pic "$work/large/optimised.bc" -o "$work/large/reference.o"
			driver "$work/large/reference.o" "$work/large/reference.c"
			printf 'PASS large recursive scalar numeric control: LLVM O%s\n' "$level"
		done
	fi
fi
[ ! -s "$work/blocked.log" ] || { cat "$work/blocked.log" >&2; exit 1; }
# Keep the ordinary LLVM numeric/ABI oracle independent of native stack checks.
if [ -n "${AMD64_RAW_OPT:-}" ] && [ -n "${AMD64_RAW_LLC:-}" ]; then
	reference_runtime=none
	if [ "$rooted" = 1 ]; then reference_runtime=minimal; fi
	run env MEH_BACKEND=llvm "$compiler" emit-ir "$work/main.meh" --stdlib "$stdlib" \
		--freestanding --runtime "$reference_runtime" --target linux/amd64 --force -o "$work/reference.ll"
	run "$AMD64_RAW_OPT" --passes=internalize,globaldce,verify \
		--internalize-public-api-list=mehfn.Recur,mehfn.BitRecur,mehfn.MutualA,mehfn.Borrowed,mehfn.BorrowedStack,mehfn.BorrowedFloat "$work/reference.ll" -o "$work/reference.bc"
	printf '#define LLVM_CONTROL 1\n#define PREFIX "mehfn."\n' > "$work/reference.c"
	cat "$driver_source" >> "$work/reference.c"
	for level in 0 2; do
		passes=verify; if [ "$level" = 2 ]; then passes='default<O2>,verify'; fi
		run "$AMD64_RAW_OPT" "--passes=$passes" "$work/reference.bc" -o "$work/optimised.bc"
		run "$AMD64_RAW_LLC" -O"$level" -filetype=obj -relocation-model=pic "$work/optimised.bc" -o "$work/reference.o"
		driver "$work/reference.o" "$work/reference.c"
	done
fi
if [ "$rooted" = 1 ]; then
	printf 'Native amd64 frame roots: borrowed pointers, staged/stack arguments, FP results, fresh native root providers and repeated migration pass\n'
else
	printf 'Native amd64 recursive scalar frames: direct/mutual recursion, numeric ABI and repeated migration pass\n'
fi
