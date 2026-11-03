# AMD64 architecture support

`@inc amd64` owns long-mode instruction rules only. Compiler lowering, frame
allocation, symbolic layout, branch relaxation and object relocation records
belong to consumers. It does not import the compiler or an object container.

The initial supported families are NOP, RET, INT3, UD2, SYSCALL, direct JMP/CALL
and all sixteen Jcc conditions; register PUSH/POP; register and immediate MOV;
and register ADD/OR/ADC/SBB/AND/SUB/XOR/CMP/TEST. MOV loads/stores and LEA use
typed memory operands. Other forms are errors. This is an architecture
foundation, not a native CPU backend.

[`amd64obj`](../amd64obj/README.md) consumes these instructions for structured
Mach-O/ELF output, symbolic reference resolution and branch relaxation.

`Instruction` uses explicit destination/source registers. `GPR(0..15, width)`
selects an 8/16/32/64-bit view of RAX..R15. `HighByte(0..3)` selects AH..BH;
REX combinations that cannot name those registers are errors. `RegisterName`,
`Aliases` and `WriteMask` expose names, physical aliases and partial-write rules,
including zero extension on 32-bit writes. Constructors retain invalid inputs
so encoding and formatting diagnose them consistently.

Direct branches carry a signed byte `immediate` from the **end** of the
instruction and an explicit `displacementWidth` of 8 or 32. CALL requires 32.
Jcc uses architectural conditions 0..15. MOV immediates use signed bit patterns
of the selected destination width; 64-bit MOV always emits the full immediate.
Unused operands are rejected.

`MemoryOperand` uses 64-bit base/index registers, scale 1/2/4/8 with an index,
and signed byte displacements. Missing base/index supports sign-extended absolute
disp32; RIP-relative operands require both absent. RSP cannot be an index; R12
can. Encoding chooses disp8 where possible, retains mandatory displacements for
RBP/R13, and emits SIB for RSP/R12 or absent bases. MOVLoad/MOVStore use
`destination` for the data register, including stores; LEA uses it as the result.

`Encode` produces bytes without assembly text. `Decode` returns an instruction,
consumed byte count and error. Unsupported, truncated or overlength inputs
return no instruction and a zero count. Redundant prefixes outside the supported
subset are rejected. Trailing bytes belong to the caller's instruction stream.
`Format` provides Intel assembly, requiring `.intel_syntax noprefix`; branches
use a repeated numeric local label and explicit `{disp8}`/`{disp32}` to preserve
width with compatible assemblers. This optional spelling is not an emission path.

`DescribeFixup`, `PatchDisplacement`, `ResolvePC` and `ResolveFixup` describe or
patch direct branch and RIP-relative memory fields. They retain opcode bytes and check signed
ranges, instruction-end overflow and target/addend arithmetic. They return only
the first instruction and never mutate the input. No branch is silently widened.
All feature-aware entry points currently require zero; only the `generic` CPU
profile is implemented.

On macOS, run the independent Apple Clang and LLVM MC controls explicitly:

```sh
AMD64_TEST_LLVM_MC=/path/to/llvm-mc \
  sh tests/amd64/families_test.sh /path/to/mehc
```

The corpus covers 43,509 instructions and 240,315 emitted bytes with native and
LLVM host compilers. Both assemblers independently reproduce the entire byte
stream. Tests check decoded operands, consumed lengths, every truncation point,
branch/immediate boundaries, all supported register combinations, REX/high-byte
rejection, alias/write masks, feature policy, malformed inputs and fixup overflow.
Addressing fields are exhausted independently of the data-register matrix,
including displacement boundaries, R12 indexing and absent bases.
This does not establish compiler ABI or physical Intel runtime acceptance.
