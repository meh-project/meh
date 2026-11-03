.text
// Separate tail-call atoms let LLD discard unused compatibility entries.
.subsections_via_symbols
.globl _meh_alloc
_meh_alloc:
	jmp _mehfn.classAlloc
.globl _meh_alloc_bytes
// LLD cannot alias a dylib symbol; preserve the ABI with a tail call.
_meh_alloc_bytes:
	jmp _malloc
.globl _meh_retain
_meh_retain:
	jmp _mehfn.retain
.globl _meh_release
_meh_release:
	jmp _mehfn.release
.globl _meh_chan_new
_meh_chan_new:
	jmp _mehfn.chanNew
.globl _meh_str_new
_meh_str_new:
	jmp _mehfn.strNew
.globl _meh_str_from_cstring
_meh_str_from_cstring:
	jmp _mehfn.strFromCstring
.globl _meh_list_new
_meh_list_new:
	jmp _mehfn.listNew
.globl _meh_map_new
_meh_map_new:
	jmp _mehfn.mapNew
.globl _meh_map_set
_meh_map_set:
	jmp _mehfn.mapSet
.globl _meh_map_get
_meh_map_get:
	jmp _mehfn.mapGet
.globl _meh_map_delete
_meh_map_delete:
	jmp _mehfn.mapDelete
.globl _meh_map_len
_meh_map_len:
	jmp _mehfn.mapLen
.globl _meh_map_iter
_meh_map_iter:
	jmp _mehfn.mapIter
.globl _meh_map_retain
_meh_map_retain:
	jmp _mehfn.mapRetain
.globl _meh_map_release
_meh_map_release:
	jmp _mehfn.mapRelease
