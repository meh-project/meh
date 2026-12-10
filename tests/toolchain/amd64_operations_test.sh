#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: amd64_operations_test.sh COMPILER [STDLIB]}
stdlib=${2:-$root/stdlib}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-amd64-operations.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/unit"
cp "$root/mehc/amd64/machine/amd64_operations.meh" "$root/mehc/amd64/lowering/statements/amd64_local.meh" "$root/mehc/amd64/abi/amd64_scalar_argument_copies.meh" "$root/mehc/amd64/machine/amd64_register_helpers.meh" "$root/mehc/amd64/machine/amd64_register_forwarding.meh" "$root/mehc/amd64/lowering/statements/amd64_temporaries.meh" "$root/mehc/amd64/machine/amd64_stack_verify.meh" "$root/tests/toolchain/fixtures/amd64_operations_unit.meh" "$tmp/unit/"
cp "$root/mehc/amd64/lowering/expressions/amd64_scalar_zeroes.meh" "$tmp/unit/"
cp "$root/mehc/amd64/abi/amd64_scalar_frames.meh" "$tmp/unit/"
cp "$root/mehc/amd64/abi/amd64_frame_operands.meh" "$tmp/unit/"
cp "$root/mehc/amd64/machine/amd64_size.meh" "$root/mehc/amd64/machine/amd64_stack_traffic.meh" "$root/mehc/amd64/machine/amd64_value_reuse.meh" "$root/mehc/amd64/abi/amd64_process_frames.meh" "$tmp/unit/"
{
 printf '@mod mehc\n@inc amd64\n@inc amd64obj\n'
 sed -n '/^fn amd64GuardConstantData(/,$p' "$root/mehc/amd64/machine/amd64_loop_size.meh"
} > "$tmp/unit/amd64_loop_cost.meh"
for file in amd64_preserved_homes amd64_promotion; do sed '/^@inc compiler$/d' "$root/mehc/amd64/machine/$file.meh" > "$tmp/unit/$file.meh"; done
cp "$root/tests/toolchain/fixtures/amd64_preserved_homes_unit.meh" "$tmp/unit/"
{
 printf '@mod mehc\n@inc strings\n'
 sed -n '/^fn amd64ParameterHome(/,/^}/p' "$root/mehc/amd64/abi/amd64_scalar_module.meh"
 printf 'extend class AMD64ScalarModule\n{\n'
 sed -n '/^[[:blank:]]fn abiSymbol(/,/^[[:blank:]]}/p' "$root/mehc/amd64/abi/amd64_scalar_module.meh"
 printf '}\n'
} > "$tmp/unit/amd64_module_methods.meh"
"$compiler" script --stdlib "${stdlib:-$root/stdlib}" "$root/tests/toolchain/localise_compiler_fixture.meh" "$tmp/unit"
if ! "$compiler" build "$tmp/unit" --stdlib "$stdlib" --static-runtime --static-stdlib -o "$tmp/check" > "$tmp/build.log" 2>&1; then cat "$tmp/build.log" >&2; exit 1; fi
"$tmp/check"
