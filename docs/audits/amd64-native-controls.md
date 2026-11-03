# Native CPU emission controls

Work began on branch `amd64` from clean source commit
`08cefd737057cd3643e0507fd50b0a6e19fb9087`. The installed compiler and installation
were left untouched. Outstanding implementation and acceptance are in root
[TODO.md](../../TODO.md).

## Initial architecture controls

Host: macOS 26.7.1 (25G241), ARM64. Baseline compiler: `mehc v0.76.0-dirty`,
SHA-256 `d67704c32a62b86e3a46d6a5785bacdd69875154b6d186c6b73e3ba2f60f6101`.
An unchanged binary copy is retained for this session at
`/tmp/meh-amd64-controls/baseline-mehc`. This temporary location is not a durable
release artefact; reproduce controls with the recorded source/compiler identities.

The preserved compiler rebuilt `mehc/` into an isolated temporary output using
external checkout stdlib, static runtime/stdlib and a temporary cache. The first
attempt without a temporary cache failed to create the default shared-runtime
directory; the isolated static build passed. Rebuilt compiler SHA-256:
`16cfb70eafd41640d33ab8e3b2df5847f0c7069973f51a3f2a6afd9208aba949`.
This single build is a source control, not the required three-generation fixpoint.

Independent assemblers are Apple Clang 21.0.0 (clang-2100.4.1.1) and explicitly
selected Homebrew LLVM MC 23.1.4. Architecture controls compile the test producer
with each existing host backend, then compare generated instruction bytes with
each assembler's Mach-O text section. Test-tool selection does not change
production tool-discovery policy. No amd64 compiler backend has been enabled.

Initial result: 11,374 control-flow/register instructions (35,775 bytes) passed
under both baseline host backends against both independent assemblers. This
includes all truncation points and decoded operands, signed boundary/addend
checks, invalid feature masks, malformed prefixes and register write/alias rules.
No amd64 execution or ABI acceptance is implied by architecture-byte checks.

The next architecture increment adds typed MOV/LEA memory operands. The expanded
43,509-instruction, 240,315-byte corpus passed both host backends and both
assemblers, including ModRM/SIB register fields, signed displacement boundaries,
RIP-relative fixups, high-byte restrictions with extended address registers and
every truncation point. A freshly rebuilt source compiler also ran the controls.
