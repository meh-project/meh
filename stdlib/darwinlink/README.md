# Darwin linker arguments

`@inc darwinlink` describes native macOS ARM64 executable and dylib links.
`Description` holds output kind/path, SDK root/version, deployment target,
install name, undefined-symbol policy, dead stripping and ordered arguments.
`Arguments` renders Apple-style linker arguments without invoking tools or
consulting the filesystem. `outputPosition` places the output option within
the ordered inputs when compatibility requires that precedence.

`DirectFlags` translates `-Wl,...` and `-Xlinker` forwarding, retaining order
and operand boundaries. Unknown native options reach the selected linker;
incompatible compiler-only options return errors. Native options that share
compiler spellings, including `-S`, `-O2`, `-arch` and `-target`, remain native.
`OptionOperands` exposes the shared operand counts for raw linker options.
`SplitFlags` splits declarative strings with single/double quotes and backslash
escaping, preserving spaces and empty arguments. It performs no shell expansion,
substitution or comment processing. `VersionNumber` validates the native
16/8/8-bit platform version fields.

The compiler uses this common description for native Darwin executables and
dylibs. Tool selection, SDK discovery, compiler-runtime files and execution
belong to the compiler. ELF/GNU and other target dialects retain their existing
paths. Mach-O input processing and linking in `mld` remain a separate milestone.

```sh
sh tests/toolchain/darwin_link_description_test.sh /path/to/mehc
bash tests/toolchain/darwin_direct_link_test.sh /path/to/mehc
sh tests/toolchain/native_tool_selection_test.sh /path/to/mehc
```

The controls exercise both compiler backends, image metadata, quoted paths,
ordered forwarding, SDK/deployment cache invalidation, explicit linker errors,
Apple ld, available Mach-O LLD and compatible wrappers. An independent Go
Mach-O reader checks the linked deployment/SDK versions, rpaths and install
names. Compiler traps verify that native links and cache lookups do not probe
LLVM C/C++ compilers when those sources are absent.
