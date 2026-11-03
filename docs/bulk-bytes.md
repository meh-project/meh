# Portable bulk byte operations

Byte-list allocation now clears storage through `bytesZeroRaw`; byte slicing
copies through `bytesMoveRaw`. Both are internal, pure Meh runtime helpers.
Wide accesses require aligned addresses and complete words. Differently aligned
ranges use byte accesses, and overlapping moves copy in the appropriate direction.
No coroutine assembly or hosted memory function is required.

`binary.Clone` uses the existing copying slice operation, avoiding a zero-filled
allocation followed by checked assignment of every byte. Empty and nil inputs
still return allocated, independent empty byte lists. The interpreter now handles
byte slices with the same clamped bounds and preserves opaque bytes for host calls,
including when the input is a byte-list literal.

The replacement is limited to byte allocation, slicing and cloning. Cryptographic
comparisons, explicit secret clearing, partial I/O and forward-propagating codec
copies retain their existing implementations and contracts.

## Measurements

The retained [probe](../tests/toolchain/fixtures/byte_loop_probe/main.meh) warms
both paths, then measures seven alternating pairs. Each clone is allocated,
compared byte-for-byte and released. The former Clone body remains in the probe
as `originalClone`; both paths use the same runtime and compiler, so this isolates
the cloning change rather than attributing allocation improvements to it.
Probe executions ran sequentially on Darwin ARM64 after their builds completed.
The machine was not isolated from other work. Medians are nanoseconds per clone-and-verify operation:

| Backend | Bytes | Former Clone body | Copying slice |
| --- | ---: | ---: | ---: |
| Native | 0 | 187 | 214 |
| Native | 8 | 240 | 244 |
| Native | 4096 | 31,609 | 15,989 |
| Native | 1,048,576 | 8,139,667 | 4,060,272 |
| LLVM | 0 | 170 | 183 |
| LLVM | 8 | 448 | 329 |
| LLVM | 4096 | 143,705 | 74,220 |
| LLVM | 1,048,576 | 37,102,347 | 19,088,025 |

At 4096 bytes, native clearing fell from 9076 to 470 ns. LLVM clearing was
93 versus 106 ns: its existing loop was already efficiently lowered. These are
workload measurements, with small-call overhead and backend trade-offs; they do
not establish an application-wide speedup. No channel loops were replaced.

## Verification

Run the focused regression with:

```sh
sh tests/toolchain/bulk_bytes_test.sh "$compiler"
```

It checks native and LLVM guard-page boundaries, all relative byte alignments,
both overlap directions, unchanged surrounding storage, exact clearing, nil and
empty clones, independent mutation, literal inputs and extreme/omitted bounds.
Both compiled runs require exact output and zero leaks. The same clone fixture
runs in script mode. The production helpers are also built with the freestanding
minimal runtime and executed under QEMU when available.

Additional acceptance used the existing interpreter suite, native/LLVM binary\nlibrary programmes and native/LLVM slice
boundary tests, plus the combined address/undefined sanitisers. Benchmark runs
also reported zero leaks. The native three-generation static self-hosting gate
passed in 259 seconds; normalised generations two and three were identical,
with an unchanged compiler/stdlib source manifest.

Exploratory script execution of the broader
`binarypkg.meh` fixture reproduced its existing `binary.Join` bounds failure
with both the original and updated library; the focused clone tests and
interpreter suite passed.

To reproduce timings, build the probe with `--runtime full --static-runtime
--static-stdlib --stdlib "$PWD/stdlib" --force`, selecting native or
`MEH_BACKEND=llvm`, then execute it with `MEH_LEAK=1`. Timing rows contain byte
count, repetition count, round, copy/move, clear/bulk-clear and clone/bulk-clone
elapsed nanoseconds. Clone repetitions are capped at 2000.
