# Apple developer-tool discovery

`@inc appletools` resolves macOS developer installations, SDKs and utilities
using native filesystem operations. It launches no discovery tools.

- `DeveloperDirectory()` honours `DEVELOPER_DIR` (an Xcode app or developer
  directory), the system selection symlink, then standard Xcode/CLT locations.
- `SDKDirectory(developer, selector)` resolves macOS SDK aliases, versioned
  names, canonical names from SDK metadata, and explicit directory paths.
- `ToolchainDirectories(developer)` resolves the ordered `TOOLCHAINS` list by
  path, bundle name or metadata identifier, including user/shared toolchains.
- `Tool(name)` locates an executable in the selected SDK/toolchains and
  developer directory. Unknown explicit selections fail without substitution.
  `ToolWithSDK(name, selector)` lets an explicit SDK override `SDKROOT`.

`StringProperty(bytes, key)` reads a root dictionary string in binary or XML
property-list metadata. It bounds input and decoded-key work to 1 MiB, checks
references and lengths, rejects duplicate root keys and validates UTF-16.
It does not deserialise unrelated values. XML uses the shared parser, discards
only Apple's standard plist format declaration, and never loads external DTDs
or entities.

The compiler uses these helpers for SDK/compiler-runtime discovery, the default
Darwin/ARM64 linker, and Apple assembly, stripping and debug utilities. Explicit
foreign compilers and linkers retain their separate selection policies.

```sh
sh tests/toolchain/appletools_test.sh /path/to/mehc
```

The native/LLVM controls cover independent Apple plist output, malformed
metadata, Xcode/CLT layouts, aliases and paths with spaces, ordered identifiers,
explicit failures, zero leaks and host `xcrun`/`xcode-select` lookup parity.
