# Memory operation tracing

Current acceptance covers the Darwin ARM64 native backend. The LLVM concurrent
fixture also crashes against the unmodified runtime with tracing disabled
(`bytesZeroRaw`); LLVM trace acceptance remains deferred.

Build an instrumented programme and keep its exact unstripped executable:

```sh
mehc build program.meh --runtime full --static-runtime --static-stdlib \
  --profile-symbols --strip never -o program
MEH_MEMORY_TRACE_OUTPUT=program.memtrace ./program
mehc script scripts/memory-trace.meh program.memtrace ./program
mehc script scripts/memory-trace.meh --json --site MyFunction program.memtrace ./program
mehc script scripts/memory-trace.meh --events program.memtrace ./program > events.json
```

When testing a checkout, pass `--stdlib /path/to/checkout/stdlib`. Recording
needs an explicitly full runtime. Ordinary automatic-runtime and focused leak
builds cannot activate tracing through environment variables; their binaries
omit trace helpers, state and environment controls.

The decoder runs under `mehc script` and needs `nm`. Static runtime/stdlib linkage puts return PCs
in one image; the decoder uses a known runtime callback address to remove ASLR.
Use the exact executable from the capture. The trace does not authenticate its
binary. Attribution is function plus instruction offset, with up to eight
bounded return PCs, rather than DWARF source lines.

## Capture controls and reports

`MEH_MEMORY_TRACE_OUTPUT` selects a binary output file, created with mode 0600.
`MEH_MEMORY_TRACE_MAX_EVENTS` bounds retained records (default 100000, maximum
1000000). `MEH_MEMORY_TRACE_MAX_OBJECTS` bounds the live-address registry (a
power of two from 1 to 1048576, default 65536).

The decoder reports allocation/copy/ARC counts, requested allocation bytes,
live and peak tracked requested bytes, completed lifetimes, largest live
allocations and operations grouped by user call site. `--json` provides the
same information for comparisons; `--events` includes individual records.
`--site TEXT` filters the reported sites and exported events; global counters
still describe the entire capture. `--limit N` controls table lengths.

Tracked objects receive allocation IDs independent of addresses, including when a
freelist reuses an address. Metadata identifies runtime categories: string,
list/byte storage, map, set and class. Reference events record the actual atomic
before/after transition. Class deallocator entry/exit records identify the
callback; nested allocations/frees show its activity. Copy records contain
source and destination addresses and copied byte counts. Allocator-reuse records
identify size-class reuse. Coroutine addresses and native worker thread IDs
provide execution context; coroutine addresses can be reused and can be
correlated with `MEH_CORO_TRACE_OUTPUT` lifecycles.

Records stop at the capacity limit, but accounting and the bounded registry
continue. The header reports dropped events and registry overflows; either
makes the capture incomplete. Registry overflow also makes tracked-live counts
partial. ID zero denotes an allocation absent from the registry, including
objects created before recording began. Never interpret a missing free in an
incomplete capture as proof of a leak.

## Boundaries

Recording uses preallocated raw buffers and no managed allocation or formatting
inside the recorder. A diagnostic lock serialises record publication and ARC
operations to preserve transition ordering. It changes scheduling and adds
substantial overhead: compare operation counts, not traced execution times.

Requested-byte totals count raw allocator requests once. Logical category/size
metadata is additional context and must not be added again. Capacity is the
allocator block's usable size, not RSS. VM chunks, coroutine stacks, foreign
allocators and tracer storage are separate; the decoder reports tracer storage.
Live-at-stop allocations include expected runtime state and are not a leak
verdict. Keep using the focused leak checker where appropriate.

The initial implementation covers native runtime allocation/free, managed ARC
helpers, class deallocator callbacks and shared byte-copy helpers. It does not
capture every compiler-emitted copy, exact declared type, compile-time ownership
boundary, typed channel transfer or language-pool event. Freelist reuse is
allocator activity, not a language-pool measurement. It does not detect invalid
reads/writes. Captures are written on orderly runtime shutdown; aborts, signals
and crashes can lose the buffered capture. Outside a coroutine, stack capture
is limited to the immediate return PC because no runtime stack bound is known.
