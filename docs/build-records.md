# Build records

`mehc plan` describes a build before compilation, and `mehc modules` lists
its resolved sources. To inspect the decisions made during a build, supply
a new record path. Each invocation writes a separate JSON record.

```sh
mehc build app --record cold.json
mehc build app --record warm.json
mehdep --why main cold.json
mehdep --format dot cold.json > build.dot
mehdep --format svg cold.json > build.svg
```

The `mehdep/v1` model contains the final exit status and a list of events.
Each event gives its compilation unit, kind, source, destination and detail.
Pass `--unit PATH` to focus a query on one build unit. The ARM64 backend
records the edge which first retained each function. A why query walks those
edges to an entry point, export or other compiler root.

Module inclusion and generic instantiation record source-level decisions.
Source events carry digests of the exact parser inputs. Phase durations use
milliseconds. Cache rejection events identify the record and reason. Reuse
events identify restored artefacts and the selected compiler cache epoch.
An AMD64 hosted object-cache hit identifies its object record and identity.
A warm replay can restore a complete executable before function reachability
runs. Its record describes the replay and the restored executable.

After a source edit, `reuse-parse` identifies files read from the syntax
cache. `reuse-checked-body` and `reuse-native-function` identify functions
that skipped body checking and native code generation respectively.
`reuse-machine-code` identifies a later hit after lowering, and `reuse-object`
identifies a cached assembly object. A callee, type layout or assembly include
change can invalidate a contribution in another file.
