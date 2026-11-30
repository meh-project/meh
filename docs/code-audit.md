# Compiler, runtime, standard library and tools audit

This audit covers revision `6aec78c1`. It focuses on source selection,
collection semantics, input handling and tool I/O. Relative import resolution
and Windows archive containment have the highest priority.

## High priority

### Relative imports can resolve to the wrong directory

The analyser deduplicates imports by their written name before resolving
relative paths against the importing directory. Two modules that each import
a sibling directory with the same name therefore share one import record.
A two-module check failed to resolve the second import and passed when that
directory was given a distinct name. Key relative imports by their resolved
identity and keep diagnostic sites tied to the importer.
[Import resolution](../mehc/compiler/b_analyzer_loader.meh#L594)

### Windows archive extraction can follow links outside the destination

The TAR extractor applies Unix path rules to symlink targets. Windows treats
backslashes as separators and accepts Windows absolute paths. The preflight
checks run before archive links exist, so they cannot establish containment
for later writes through those links. This finding follows from source review.
Validate paths and link targets with host path rules and enforce containment at
write time.
[Archive extraction](../stdlib/tar/extract.meh#L13)
[Windows path rules](../stdlib/os/path_windows_x86_64.meh#L8)
[Windows link creation](../stdlib/runtime/syscall_link_windows_x86_64.meh#L55)

## Medium priority

### Directory and import checks disagree on target variants

The directory selector treats WASM width suffixes as ordinary filenames.
On Darwin, two WASI-only variants of the same function produced a duplicate
declaration. A freestanding WASI inventory showed the same conflict. For
FreeBSD AMD64, a directory check selected the combined variant, but importing
that directory loaded both the OS-only and combined files because the import
loader computes a different base name. Share target ranking and basename rules
across project, import and editor discovery.
[Project source selection](../mehc/build/driver/build_spec.meh#L340)
[Import source selection](../mehc/compiler/b_analyzer_loader.meh#L47)

### Float keys disagree with scalar equality

The native runtime hashes and compares float keys by their raw bytes.
On Darwin ARM64, `0.0 == -0.0` evaluated to true, yet a map lookup and set
membership test using the opposite sign both missed. Inserting both signs
produced two entries in each collection. Define float key equality explicitly
and keep hashing and comparison consistent with it.
[Shared hash table](../stdlib/runtime/hash_table.meh#L8)

### A partial stdio frame delays earlier language server replies

The language server drains readable input before dispatching queued requests.
A read of the next frame can block even when the queue already contains a
complete request. With an ordinary notification split across two writes, the
initialisation reply arrived only after the second write. Dispatch complete
frames while retaining incomplete input for a later read.
[Inbox](../tools/mehlange/inbox.meh#L27)
[Frame reader](../tools/mehlange/protocol.meh#L12)

### JSON parsing has unbounded nesting and quadratic object insertion

The parser recurses into arrays and objects without a nesting limit. Each
object member also goes through `Set`, which scans all preceding keys for a
match. Valid objects with 1,000, 2,000 and 4,000 distinct keys took 16, 48 and
181 ms in one Darwin ARM64 run. The language server parses JSON before
validating the message. Bound nesting and use indexed insertion while
preserving object order and duplicate-key semantics.
[JSON parser](../stdlib/json/parse.meh#L52)
[Object insertion](../stdlib/json/json.meh#L144)
[Language server JSON input](../tools/mehlange/inbox.meh#L17)

### HTTP clients and reporting tools ignore short writes

Both HTTP/1 client paths make one write call and discard the byte count.
Plain TCP forwards the count from the operating system, so a successful short
write can leave the request incomplete while the client waits for a response.
The `mehdep`, `mehprof` and `mob` output paths also discard the returned
count. Reuse write loops that handle partial progress and fail on zero progress.
[HTTP streaming client](../stdlib/http/client.meh#L116)
[HTTP buffered client](../stdlib/http/client.meh#L184)
[TCP write](../stdlib/net/conn.meh#L53)
[mehdep output](../tools/mehdep/main.meh#L109)
[mehprof output](../tools/mehprof/main.meh#L65)
[mob output](../tools/mob/inspection.meh#L63)

## Lower priority

- **Grouped checks depend on path spelling.** Checking the same file through an
  equivalent relative path containing `..` lost its compiler module context.
  Resolve the source's identity before matching it to a group. Preserve
  filesystem resolution order across symlink components.
  [Group discovery](../mehc/check.meh#L30)
- **TAR extraction rejects a trailing separator.** The same regular archive
  extracted to a new absolute destination with no trailing slash. With a
  trailing slash, the ancestor loop passed the intended boundary and rejected
  an existing parent. Compare the destination and its ancestors using the same
  path representation. [Ancestor check](../stdlib/tar/extract.meh#L118)

## Fixes and collection equality

Relative imports use an importer-relative identity. Project builds, module
imports and the editor share target variant selection. Grouped checks resolve
equivalent path spellings. TAR extraction reserves a fresh directory and
populates directories and files before creating links. The JSON parser accepts
up to 256 nested containers and preserves member order when replacing a
duplicate key. The language server retains incomplete stdio frames between
reads. HTTP requests and tool output retry partial writes.

Map keys and set elements of type `float32` or `float64` use IEEE equality.
Either signed zero finds, replaces or removes an entry inserted with the
other sign. Each NaN insertion creates a distinct iterable entry. Lookup
and deletion by NaN miss, including when passed a key taken from iteration.
Dropping the collection releases these entries. Repeated insertions of the
same NaN bit pattern also share a hash, increasing probe lengths. The runtime
ABI changed to 7 to carry the float key comparison kind.

Records and tuples are currently unsupported as map keys. Ordinary record
equality compared floating-point fields according to IEEE equality in the
ARM64 probe. Whole-map comparison remains backend-dependent. Darwin AMD64
compares map identity, so aliases compare equal and separately allocated maps
with identical entries compare unequal. The Darwin ARM64 analyser accepts
the same expression and its backend rejects it.

## Review of the four audit fixes at `fdae512b`

The four fix commits span `2f2437d0` through `a105348d`. The following
findings cover the changed paths and the callers that depend on them.

### High priority

- **Coroutine scope records can be reclaimed twice.** On an ownerless scope,
  child completion drops the group lock before attempting reclamation. The
  final discovery guard also drops its reference, unlocks and then reads the
  child count. Either worker can return the record to its pool while the
  other still uses it. Give the final release to the worker that observes
  zero owners, children and guards under the group lock.
  [Child completion](../stdlib/runtime/coro_scope.meh#L375) ·
  [Guard release](../stdlib/runtime/coro_discovery.meh#L149)
- **OpenBSD AMD64 stack growth still uses two wrong offsets.** The signal
  installation writes flags at byte 24, leaving the actual flags at byte 12
  clear. The context setter writes the new stack limit to saved R12 at byte
  64. The runtime reads the limit from R15, saved at byte 88. Stack growth
  consequently lacks its requested alternate-stack delivery and restores
  the wrong register. Use offsets checked against the platform headers.
  [Signal installation](../stdlib/runtime/asm/context_openbsd_x86_64.s#L131) ·
  [Stack-limit setter](../stdlib/runtime/asm/context_openbsd_x86_64.s#L295) ·
  [OpenBSD signal action](https://raw.githubusercontent.com/openbsd/src/master/sys/sys/signal.h) ·
  [OpenBSD AMD64 signal context](https://raw.githubusercontent.com/openbsd/src/master/sys/arch/amd64/include/signal.h)
- **OpenBSD and NetBSD AMD64 condition waits can deadlock the scheduler.**
  Both implementations pass the condition address to the mutex unlock
  routine. This clears the condition counter and leaves the scheduler mutex
  held across the wait. Pass the saved mutex argument to the unlock routine.
  This bug predates the reviewed changes.
  [OpenBSD wait](../stdlib/runtime/asm/context_openbsd_x86_64.s#L236) ·
  [NetBSD wait](../stdlib/runtime/asm/context_netbsd_x86_64.s#L289)
- **TLS 1.3 servers ignore the client's declared signature scheme.** The
  initial and post-handshake client-authentication paths verify the signature
  using the certificate key alone. A trusted certificate and valid signature
  are still required, but the server can accept a scheme declaration that
  disagrees with the signature or its CertificateRequest. Check both the
  requested schemes and the declared scheme at each verification site.
  [Handshake](../stdlib/tls/live13_server.meh#L113) ·
  [Post-handshake authentication](../stdlib/tls/live13_auth.meh#L55) ·
  [RFC 8446 §4.4.3](https://datatracker.ietf.org/doc/html/rfc8446#section-4.4.3)
- **HTTP/2 DATA can exceed the peer's flow-control window.** The new writer
  splits bodies into frames, then sends every frame without tracking stream
  or connection credit. A request sent 65,536 DATA bytes on a connection
  with the default 65,535-byte windows and no updates. Both receive paths
  replenish only the connection.
  A compliant peer can reject an oversized transfer or wait indefinitely for
  stream credit. Track the two windows independently in each direction.
  [Writer](../stdlib/http/http2.meh#L288) ·
  [Client receive](../stdlib/http/http2.meh#L402) ·
  [Server receive](../stdlib/http/http2.meh#L471) ·
  [RFC 9113 §6.9](https://httpwg.org/specs/rfc9113.html#WINDOW_UPDATE)

### Compiler and tool correctness

- **An unrelated module can break a direct compiler check.** The loader
  publishes a sibling's parse diagnostics before checking its module name.
  A direct check that passed at `6573f22a` now fails on a parse error in
  another explicitly named module in the same directory.
  Limit those diagnostics to the module being checked, preserving errors
  from genuine siblings. [Sibling loading](../mehc/compiler/b_analyzer_loader.meh#L96)
- **POOKA tools can overwrite a newly created output or publish a short
  object.** Both publishers check for existence and later rename over the
  destination. A concurrent creator can lose its output on POSIX. The
  round-trip command also ignores a successful short write. Use a
  no-replace operation to publish and check every byte before publication.
  [Round trip](../tools/mob/pooka.meh#L41) ·
  [Linker publication](../tools/mld/pooka.meh#L92)
- **The Darwin linker publishes an executable before setting its mode.**
  It renames the staged 0644 image over the destination, then calls
  `Chmod` by destination name. A concurrent launch can fail during that
  interval. A permission-setting error leaves the old executable replaced
  by an unusable image. Set the executable mode on the staged file before
  the rename.
  [Staging](../tools/mld/darwin_output.meh#L22) ·
  [Mode change](../tools/mld/darwin.meh#L11)
- **The language server changes a Windows drive root into a relative path.**
  The URI decoder removes the leading slash, then normalises away the drive's
  trailing slash. Both `file:///C:/` and `file:///C:/a/..` decode to `C:`.
  Opening a drive root as a workspace can therefore resolve
  against that drive's current directory. Preserve the drive root separately
  from its path components. [URI decoder](../tools/mehlange/protocol.meh#L169)
- **The runtime symbol audit miscounts C++ definitions.** Its scanner expects
  an opening brace directly after the parameter list, missing a definition
  qualified with `noexcept`. It also counts definition-like text in string
  literals. The release check can consequently report a missing symbol or
  pass one that is absent. Count definitions using compiler output or a
  scanner that understands both constructs.
  [Definition scan](../tools/meh-tools/audit_runtime.meh#L86)

### Verification

A freshly bootstrapped compiler reproduced the sibling diagnostic and HTTP/2
window findings on Darwin ARM64. Isolated runs of the URI and symbol-scanning
functions reproduced both tool findings. Shape lint, framed language-server
stdio, HTTP/2 and JSON regressions passed. Concatenated gzip members, TAR
extraction with either destination spelling, and the scoped-coroutine and
deinitialiser leak checks also passed.

The float-key suite passed all 44 checks on each of Darwin ARM64 and AMD64.
Both widths retained signed-zero and NaN behaviour. The compiler still
rejects record and tuple keys. Whole-map equality still fails to compile on
Darwin ARM64 and compares identity on Darwin AMD64. The lifetime,
BSD assembly, TLS and file-publication findings come from source inspection.
WASI was outside this acceptance run.
