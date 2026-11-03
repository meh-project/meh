# Ennui EL0 runtime

This module wraps Ennui userspace ABI v2 object syscalls for freestanding
Arm64 Meh programs. `HeapOpen`, `HeapAlloc` and `HeapClose` build a bounded
chunk heap from one-page data objects. Heap headers live in EL0 memory and
carry no kernel authority. Include the module source in an Ennui program with
`@inc` and build for `ennui/arm64` to emit ENCL v1/v2 with code, initialised
data, BSS and supported internal data-pointer fixups. Code relocations into
data remain unsupported.
