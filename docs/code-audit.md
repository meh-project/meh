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
