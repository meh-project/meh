#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${MEH_COMPILER:-$root/mehc/mehc}
tmpd=$(mktemp -d)
trap 'rm -rf "$tmpd"' EXIT HUP INT TERM

fail()
{
	echo "raw assembly: $*" >&2
	exit 1
}

find_tool()
{
	name=$1
	for candidate in "$(command -v "$name" 2>/dev/null || true)" \
		"/opt/homebrew/opt/llvm/bin/$name" \
		"/opt/homebrew/opt/llvm@23/bin/$name" \
		"/usr/local/opt/llvm/bin/$name" \
		"/usr/lib/llvm-23/bin/$name"
	do
		if [ -x "$candidate" ]; then
			echo "$candidate"
			return 0
		fi
	done
	fail "LLVM $name not found"
}

[ -x "$compiler" ] || fail "compiler not found: $compiler"
llvm_nm=$(find_tool llvm-nm)
llvm_objdump=$(find_tool llvm-objdump)
fixture="$root/tests/toolchain/fixtures/freestanding/raw_asm.meh"
linker_script="$root/tests/toolchain/fixtures/freestanding/kernel.ld"

MEH_CACHE_DIR="$tmpd/cache" "$compiler" emit-ir "$fixture" --stdlib "$root/stdlib" \
	--freestanding -T none/arm64 --runtime none --linker-script "$linker_script" \
	-o "$tmpd/raw.ll" --force >/dev/null \
	|| fail "could not emit raw assembly IR"

for instruction in 'wfe' 'sev' 'tlbi vmalle1' 'tlbi alle2' 'ic iallu'
do
	grep -q "asm sideeffect \"$instruction\", \"~{memory}\"" "$tmpd/raw.ll" \
		|| fail "IR lacks $instruction with a memory clobber"
done
grep -q 'asm sideeffect "add \$0, \$1, \$2", "=r,r,r,~{memory}"' "$tmpd/raw.ll" \
	|| fail "IR lacks output and input constraints"
grep -q 'asm sideeffect "add \$0, \$0, \$1", "=r,0,r,~{memory}"' "$tmpd/raw.ll" \
	|| fail "IR lacks in-out constraint"
grep -q 'asm sideeffect "smc #0", "={x0},0,{x1},{x2},{x3},~{cc},~{memory}"' "$tmpd/raw.ll" \
	|| fail "IR lacks fixed-register SMC constraints"
grep -q 'callbr void asm sideeffect "cbz \$0, \${1:l}", "r,!i,~{memory}"' "$tmpd/raw.ll" \
	|| fail "IR lacks rawAsmBranch callbr"

MEH_CACHE_DIR="$tmpd/build-cache" "$compiler" build "$fixture" --stdlib "$root/stdlib" \
	--freestanding -T none/arm64 --runtime none --linker-script "$linker_script" \
	-o "$tmpd/raw" --force >/dev/null \
	|| fail "could not link raw assembly fixture"
[ -z "$("$llvm_nm" --undefined-only "$tmpd/raw.elf")" ] \
	|| fail "raw assembly ELF has undefined symbols"
"$llvm_objdump" -d "$tmpd/raw.elf" >"$tmpd/raw.dis"
for instruction in 'wfe' 'sev' 'tlbi.*vmalle1' 'tlbi.*alle2' 'ic.*iallu'
do
	grep -Eq "$instruction" "$tmpd/raw.dis" || fail "linked output lacks $instruction"
done
grep -Eq 'smc[[:space:]]+#0' "$tmpd/raw.dis" || fail "linked output lacks smc #0"

expect_reject()
{
	file=$1
	pattern=$2
	shift 2
	if "$compiler" emit-ir "$root/tests/reject/$file" --stdlib "$root/stdlib" "$@" \
		--linker-script "$linker_script" -o "$tmpd/reject.ll" --force \
		>"$tmpd/reject.out" 2>"$tmpd/reject.err"; then
		fail "accepted $file"
	fi
	grep -q "$pattern" "$tmpd/reject.out" "$tmpd/reject.err" || fail "$file lacked its diagnostic"
}

expect_reject raw_asm_without_unsafe.meh 'raw memory operations require an unsafe function' --freestanding -T none/arm64
expect_reject raw_asm_dynamic.meh 'rawAsm() requires a compile-time assembly string' --freestanding -T none/arm64
expect_reject raw_asm_multiple.meh 'rawAsm() accepts one assembly statement' --freestanding -T none/arm64
expect_reject raw_asm_multiple_statements.meh 'rawAsm() accepts one assembly statement, not multiple statements' --freestanding -T none/arm64
expect_reject raw_asm_literal.meh 'rawAsm() is only available in freestanding Arm64 mode' -T macos/arm64
expect_reject raw_asm_literal.meh 'rawAsm() is only available in freestanding Arm64 mode' --freestanding -T macos/x86_64
expect_reject raw_smc_literal.meh 'rawSmc() is only available in freestanding Arm64 mode' -T macos/arm64
expect_reject raw_smc_literal.meh 'rawSmc() is only available in freestanding Arm64 mode' --freestanding -T macos/x86_64
expect_reject raw_asm_bad_constraint.meh 'asmIn() requires the literal GPR constraint' --freestanding -T none/arm64
expect_reject raw_asm_float_operand.meh 'asmIn() requires a 64-bit integer value' --freestanding -T none/arm64
expect_reject raw_asm_duplicate_memory.meh 'already has an implicit memory clobber' --freestanding -T none/arm64
expect_reject raw_asm_multiple_outputs.meh 'supports exactly one GPR output' --freestanding -T none/arm64
expect_reject raw_asm_branch_template.meh 'requires the {{taken}} placeholder' --freestanding -T none/arm64

echo "raw assembly: ok"
