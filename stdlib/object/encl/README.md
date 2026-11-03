# ENCL executable reader

`@inc object/encl` provides `encl.Decode(bytes)`, returning an indexed `Image`
or an error without a partial image. It supports legacy ENCL revisions 1/2
and chunked revision 3. The contracts are owned by Ennui's
`docs/program-format.md`, `sdk/docs/encl-v3.md` and generated ABI definitions.

Code, data, build identity and chunk offsets refer to the original input;
their contents are not copied. Metadata chunks retain file order and nesting
depth, including opaque children. Fixup destinations are relative to DATA+BSS;
target segment 0 is CODE and 1 is DATA+BSS. Legacy segment bases are independent;
revision 3 places DATA at the next 4096-byte boundary after CODE in memory.

Decoding validates complete file extents, entry/ABI requirements, reserved
fields, unique executable chunks, zero padding, metadata framing and pointer
ranges/uniqueness. A HEAD marker selects revision-3 decoding without fallback.
The reader uses explicit metadata nesting and a fixup destination map rather
than recursion or pairwise duplicate scans. It does not interpret code or
apply loader fixups.

`sh tests/pooka/encl_decode_test.sh /path/to/mehc` tests independently encoded
fixtures, truncation and invalid fields through the reader and `mob`, on both
compiler backends. `ENNUI_ROOT=/path/to/Ennui` additionally compares acceptance
with a temporary copy of the real loader; the checkout is read only.
