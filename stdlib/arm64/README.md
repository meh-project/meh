# ARM64 architecture support

The module owns architecture rules only. Compiler allocation and ownership,
assembler parsing, consumer layout/relaxation and container relocation records
stay with their consumers. Unknown or unsupported words must be retained for
inspection rather than decoded as invented instructions.

`@inc arm64` provides structured baseline ARMv8-A branches, PC-relative
addresses, integer add/subtract, register/immediate logical and move-wide
instructions.
`Encode`, `Decode` and `Format` share operand rules;
`PatchDisplacement` and `ResolvePC` check displacement alignment, range and
address arithmetic. `PatchPageOffset` validates ADD and scaled memory offsets.
No compiler, assembler, linker or object format is imported.

Supported families cover B, BL, B.cond, CBZ/CBNZ, TBZ/TBNZ, BR, BLR, RET,
ADR/ADRP and ADD/ADDS/SUB/SUBS with immediate, shifted-register and
extended-register operands; shifted AND/ORR/EOR/ANDS and complemented forms;
MOVN/MOVZ/MOVK halfword immediates; and AND/ORR/EOR/ANDS bitmask immediates.
Bitfield/extract, variable shifts, integer division, RBIT/REV variants and
CLZ/CLS are also supported. Bitfield instructions use `shift` for rotation and
`bit` for mask-end position; EXTR uses `shift` and a second source in `rm`.
Multiplication covers MADD/MSUB, signed/unsigned long forms and SMULH/UMULH.
CSEL/CSINC/CSINV/CSNEG cover conditional selection.
Single-register loads/stores cover GP byte/halfword/word/doubleword transfers,
signed extending loads and SIMD B/H/S/D/Q views.
Paired LDP/STP supports W/X and S/D/Q registers; LDPSW sign-extends two words.
PC-relative `LDRLiteral` supports W/X and S/D/Q data; `LDRSWLiteral` loads a
sign-extended word into X. Both use signed byte displacements in `immediate`.
Scalar FP supports register/immediate FMOV, FADD/FSUB/FMUL/FDIV/FNEG,
FCMP/FCMPZero, FCVT S/D and SCVTF/UCVTF/FCVTZS/FCVTZU conversions.
Vector computation supports DUP from GP/lane sources, integer ADD/SUB,
AND/ORR/EOR and FP FADD/FSUB/FMUL/FDIV.
Atomic forms cover LDAXR, STLXR, STXR, STLR and CLREX.
System forms cover MRS/MSR, SVC and YIELD.
CRC covers the complete CRC32B/H/W/X and CRC32CB/CH/CW/CX families.
All other implemented forms require no optional CPU features. Unsupported and reserved
encodings return an error and no partial instruction. The caller retains the
original word for raw disassembly. Other instruction families and optional
feature families remain unsupported. Compiler integration remains gated on
the full standalone corpus and fixup inventory.

`Encode`, `Decode` and `Format` select the generic baseline. Their
`EncodeWithFeatures`, `DecodeWithFeatures` and `FormatWithFeatures` counterparts
take an explicit feature mask; unknown bits are errors. `FeatureCRC` permits
CRC instructions. `FeaturesForCPU("generic")` returns zero, while `apple-m1`
and `cortex-a76` return the implemented optional feature subset, currently CRC.
Unknown CPU names are rejected; these profiles do not promise support for
every instruction implemented by the hardware. Formatting never enables a
feature. CRC destinations/accumulators are W registers; only X/CX data is X.

Registers carry number, width and explicit GPR, SP or ZR roles. `GPR(0, 64)`,
`SP(64)` and `ZR(64)` construct distinct operands; `Encode` checks each operand
position. Branch register operands use `rn`; comparison/test branches and
address generation use `rd`. Arithmetic uses `rd`, `rn` and (when needed) `rm`.
SP is unavailable in branch forms. Byte displacements use
the instruction PC, except ADRP, which uses 4 KiB architectural pages. Decoding
normalises test branches to W registers for bits below 32 and X registers for
higher bits. Formatting prints RET's register and uses `cs`/`cc` condition
spellings. Arithmetic aliases decode to their underlying architectural forms:
for example CMP becomes SUBS with a ZR destination. Layout, symbolic expressions,
relaxation and relocation records belong to consumers.

Logical-immediate instructions use `logical`, a `LogicalImmediate` operand
with element width, one-bit run length and the raw six-bit rotation field.
`LogicalMask(value, width)` builds a canonical operand from an integer;
`LogicalMaskValue` evaluates one. Non-flag-setting immediate forms permit an
SP destination; their register forms do not. Decode/encode retains redundant
rotation bits. Formatting prints the canonical integer mask, so assembling that
text may normalise those redundant bits while preserving semantics.

Bitfield aliases such as immediate LSL/LSR/ASR and integer sign/zero extensions
decode as SBFM/UBFM/BFM; immediate ROR decodes as EXTR. `REV` reverses the whole
register, while `REV32` accepts only 64-bit operands and reverses each word.

Accumulating multiplies require `ra`, including explicit ZR for MUL-style
aliases. Long multiplies use 32-bit sources with 64-bit destination/accumulator;
high-half multiplies have no `ra` operand. Conditional-select aliases decode
to their underlying operation and condition, such as CSET EQ becoming CSINC
with two ZR inputs and the inverted NE condition.

Addressed loads/stores use `rd` for data and `memory` for a `MemoryOperand`.
Its base is Xn/SP; offsets are bytes. Unsigned scaled, signed unscaled, pre/post
writeback and extended register offsets are explicit modes. Register offsets
use UXTW/UXTX/SXTW/SXTX and a `scaled` bit; byte accesses retain that bit even
when its shift amount is zero. `SIMD(number, width)` selects B/H/S/D/Q data
registers, including register 31. GP writeback/data overlap is rejected as
constrained unpredictable; same-number SIMD and GP registers are independent.
Unprivileged transfers and prefetch encodings remain unsupported.
Pairs use `rt2` for the second data register and `SignedOffset`, `PreIndex` or
`PostIndex` addressing. Their signed seven-bit offsets scale by access size.
Load destinations must differ; stores permit repeated data registers.

`PatchPageOffset(word, byteOffset)` accepts offsets 0..4095 for unshifted
ADD-immediate and unsigned-offset single loads/stores. Memory offsets must be
aligned to the access size. It preserves all other fields; consumers own
symbol/addend arithmetic and Mach-O relocation pairing.

`DescribeFixup(word)` reports the architectural kind, immediate width/scale,
signedness, changed-bit mask and PC basis for supported branch/address/literal
and page-offset fields. Consumers attach symbolic expressions and source
positions. `ResolveFixup(word, address, target, addend)` applies a resolved
symbol and signed addend without wrapping the address space. It uses 4 KiB
ADRP pages and low-12-bit page offsets, preserving all unrelated fields.
Layout, relaxation and container relocation numbering remain with consumers.

Scalar FP uses `SIMD(number, 32/64)` for S/D registers. `FMOVReg` handles
same-width FP moves and W/S or X/D bit transfers; numerical integer conversions
permit each W/X and S/D width combination. SP is rejected; GP ZR is explicit.
`FCMP` uses `rn`/`rm`, and `FCMPZero` uses only `rn`; neither has a destination.
`FCVT` converts between S and D. Half precision, fixed-point conversions and
other rounding/exception modes remain unsupported.

`FMOVImm` uses a raw 0..255 `immediate` field. `FloatImmediateBits(field, width)`
expands it to exact IEEE 754 bits; `FloatImmediate(bits, width)` performs the
inverse and rejects unrepresentable values, including zero, infinities and
NaNs. Formatting emits an exact decimal constant without host FP arithmetic.

Vector instructions use `elementWidth` for the element size and SIMD registers
of total width 64 or 128. Integer/DUP forms support 8/16/32/64-bit elements;
FP arithmetic supports 32/64-bit elements and logic uses byte arrangements.
The one-lane `.1d` arrangement is rejected. `VDUPGP` takes W for byte/halfword/
word elements and X for doublewords, including ZR. `VDUPLane` uses a 128-bit
`rn` and the zero-based lane index in `bit`, even for a 64-bit destination.
Aliases decode to their underlying operation, including vector MOV as VORR.

Atomic memory forms use W/X data in `rd` and a `BaseOnly` memory address with
an X/SP base. Exclusive stores require a W status result in `rs`; status/data
overlap and status/base overlap (except SP) are rejected as constrained
unpredictable. GP ZR remains explicit, including WZR status results.
`CLREX` uses an explicit 0..15 `immediate`; bare assembly CLREX decodes as 15.

MRS uses `rd` and MSR uses `rn`, both X/XZR, with a packed `systemRegister`
operand. `SystemRegister(op0, op1, crn, crm, op2)` validates and packs its fields;
constants include NZCV, FPCR/FPSR, TPIDR_EL0/TPIDRRO_EL0, CNTVCT_EL0,
CNTFRQ_EL0 and CTR_EL0. Formatting always uses the explicit `S3_3_C4_C2_0`
syntax, retaining raw encodings independently of register-name tables.
Raw field validation does not establish register availability or access rights.
SVC uses a 0..65535 `immediate`; YIELD has no operands.

Run `sh tests/arm64/families_test.sh /path/to/mehc` from the checkout on macOS.
It compares 5,055 branch/address, 114,688 arithmetic and 100,608 logical/move
instructions, plus 26,544 logical-immediate cases, with Apple Clang and LLVM MC.
Another 19,168 cases cover bitfield/extract and integer data operations.
Multiplication and conditional selection add 4,416 cases, including every
condition and register encoding.
Single memory access adds 149,454 cases, exhausting unsigned 12-bit and signed
9-bit offsets across all data forms, with index/scale and writeback checks.
Pair memory access adds 135,221 cases across every register, mode and signed
seven-bit offset, including LDPSW and destination/writeback constraints.
Literal and page-offset tests add 54,080 independent reference cases and exhaust
all 524,288 raw literal displacement fields, with overflow/alignment rejection.
Scalar FP adds 27,840 reference instructions, covering every immediate and
register field, mixed GP/FP widths and reserved encodings. Both assemblers also
independently check the IEEE bits of all 256 immediate values at both widths.
Vector computation adds 34,848 reference instructions across supported widths
and arrangements, every lane and register field. Raw DUP fields are exhausted,
including invalid sizes and redundant GP-source fields; earlier families
reject an unexpected vector arrangement.
Atomic tests add 127,244 reference cases across every data/base/status register
combination and all CLREX immediates, with overlap and unused-operand rejection.
System tests add 131,585 reference cases: all raw MRS/MSR register fields and
SVC immediates, every GP register for the named constants, and YIELD.
CRC tests add 262,144 reference cases across all three register fields and
both polynomials. Both assemblers check explicit CRC and M1/A76 profiles;
LLVM checks disabled-feature rejection. The module independently checks
baseline rejection in encoding, decoding and formatting, invalid feature masks
and unchanged baseline instruction bytes when CRC is enabled.
Symbolic fixups add 240 assembler-reference cases spanning page crossings and
positive/negative addends, with descriptor, overflow, alignment and opcode checks.
It checks invalid operands, fixups and canonical forms, and samples 100,000 words through
both compiler backends. Arithmetic/logical shift fields, extension shifts and
the 12-bit add/sub immediate field are exhausted separately from the register
boundary matrix. Reference versions are printed in the test output.
All 131,072 raw logical-immediate field combinations are also checked, including
45,312 valid encodings and their canonical value conversions.

Register roles and arithmetic forms follow Arm's
[Instruction Set Reference Guide, D2.5–D2.11](https://documentation-service.arm.com/static/6245c734b059dc5ff9a8bdab).
