# AES-GCM checks

Extended suites require the separate `meh-tests` checkout. Set
`MEH_TEST_ROOT` to its path (default: the compiler's sibling `../meh-tests`)
and export `MEH_COMPILER_ROOT` when the compiler is elsewhere. For commands
below, use `export MEH_TEST_ROOT="${MEH_TEST_ROOT:-$PWD/../meh-tests}"`
from the compiler root.

Run the combined offline suite from the repository root:

```sh
sh "$MEH_TEST_ROOT/toolchain/aes_api_test.sh" /path/to/mehc
```

`aes_native_test.sh` forwards to the same suite. It requires Ruby, a working
Meh compiler and the target assembler. It builds with nonexistent `CC`/`CXX`;
no C implementation, C test shim or Python generator is used.

The fixture covers all 310 applicable vendored Wycheproof AES-GCM vectors,
FIPS 197 AES-128/192/256 block vectors, all 256 S-box bytes and 32 independent
carry-less multiplication cases. Native checks include unaligned buffers,
in-place encryption/decryption, every tag-byte mutation, untouched output on
authentication failure, length rejection before memory access and workspace
cleanup. A second build forces CPU detection off and verifies that no hardware
primitive is entered. Instrumentation exists only in the temporary module copy.
There are 1,119 hardware checks and five unsupported-CPU checks.

Apple Silicon requires successful hardware dispatch. For other targets,
`MEH_AES_REQUIRE_HARDWARE=1` makes unexpected unsupported dispatch a failure.
`MEH_AES_TARGET=darwin/x86_64` selects the Intel/Rosetta path; `MEH_BACKEND=llvm`
checks the explicit LLVM backend.

Production key expansion, GHASH reduction and GCM orchestration are Meh.
Small assembly primitives use ARM64 AES/PMULL or x86-64 AES-NI/PCLMUL after CPU
checks. ARM64 detection supports macOS, Linux and FreeBSD; other ARM64 OSes
retain their existing unsupported policy. No software AES/multiplication
fallback or external crypto library is used. Block loops allocate no memory;
GCM uses a 384-byte scratch allocation which is volatile-wiped before release.
Opening authenticates the complete tag before writing plaintext.

Algorithm and length references:
[FIPS 197](https://csrc.nist.gov/pubs/fips/197/final),
[NIST SP 800-38D](https://csrc.nist.gov/pubs/sp/800/38/d/final).

`compiler_stdlib_source_test.sh` checks checkout-source selection against a
stale installed standard library and requires native AES. It builds the whole
standard library with missing `CC`/`CXX`, including the Meh filewatcher backend;
passing the crypto suite alone does not establish C-free library acceptance.
