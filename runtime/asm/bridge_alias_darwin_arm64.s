.text
// Separate tail-call atoms let LLD discard unused compatibility entries.
.subsections_via_symbols
.globl _meh_alloc
_meh_alloc:
	b _mehfn.classAlloc
.globl _meh_alloc_bytes
// LLD cannot alias a dylib symbol; preserve the ABI with a tail call.
_meh_alloc_bytes:
	b _malloc
.globl _meh_retain
_meh_retain:
	b _mehfn.retain
.globl _meh_release
_meh_release:
	b _mehfn.release
.globl _meh_chan_new
_meh_chan_new:
	b _mehfn.chanNew
.globl _meh_str_new
_meh_str_new:
	b _mehfn.strNew
.globl _meh_str_from_cstring
_meh_str_from_cstring:
	b _mehfn.strFromCstring
.globl _meh_list_new
_meh_list_new:
	b _mehfn.listNew
.globl _meh_map_new
_meh_map_new:
	b _mehfn.mapNew
.globl _meh_map_set
_meh_map_set:
	b _mehfn.mapSet
.globl _meh_map_get
_meh_map_get:
	b _mehfn.mapGet
.globl _meh_map_delete
_meh_map_delete:
	b _mehfn.mapDelete
.globl _meh_map_len
_meh_map_len:
	b _mehfn.mapLen
.globl _meh_map_iter
_meh_map_iter:
	b _mehfn.mapIter
.globl _meh_map_retain
_meh_map_retain:
	b _mehfn.mapRetain
.globl _meh_map_release
_meh_map_release:
	b _mehfn.mapRelease
