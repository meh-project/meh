# Runtime profiling

Build a hosted Darwin ARM64 application with `--profile-functions` to record
calls and returns in the coroutine trace. The compiler selects the full runtime.
Supply `--static` to embed matching runtime and standard-library providers.

```sh
mehc build . --static --profile-functions -o app
MEH_CORO_TRACE_OUTPUT=tasks.trace MEH_CORO_TRACE_EXTENDED=1 ./app
mehprof tasks.trace
```

`mehprof` writes a `mehprof/v1` JSON report. A CPU capture from
`MEH_PROFILE_OUTPUT` groups samples by stack and preserves the loaded image
map. A memory capture from `MEH_MEMORY_TRACE_OUTPUT` groups allocation sizes
and completed lifetimes by recorded call stack. Program counters and the
runtime slide anchor are retained for symbolisation.

Coroutine reports distinguish time running, parked and ready for dispatch.
For completed instrumented calls, inclusive running time includes nested
calls, exclusive running time subtracts them, and waiting time includes both
parked and ready intervals. Dropped records and incomplete calls are visible.
`MEH_CORO_TRACE_MAX_EVENTS` bounds retained events. Setting
`MEH_CORO_TRACE_EXTENDED=1` adds coroutine registration/removal, allocator
retry, dispatch-batch and queue-depth observations. Queue depth is measured
per scheduler shard. Counters describe the retained sample.

Function instrumentation operates on application functions and methods.
Runtime and standard-library internals and naked functions are excluded.
Ordinary builds omit the inserted entry and exit calls.
