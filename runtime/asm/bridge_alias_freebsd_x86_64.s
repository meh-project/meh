.text
// Keep the external ABI names stable while the implementations live in the
// Meh runtime. Real wrappers are required on ELF: .set creates no exported
// symbol when its target remains undefined until the final link.
.macro meh_alias name,target
.globl \name
.type \name,@function
\name:
	jmp \target
.endm
meh_alias meh_alloc, mehfn.runtimeRawAlloc
meh_alias meh_alloc_bytes, malloc@PLT
meh_alias meh_retain, mehfn.retain
meh_alias meh_release, mehfn.release
meh_alias meh_chan_new, mehfn.chanNew
meh_alias meh_str_new, mehfn.strNew
meh_alias meh_str_from_cstring, mehfn.strFromCstring
meh_alias meh_list_new, mehfn.listNew
meh_alias meh_map_new, mehfn.mapNew
meh_alias meh_map_set, mehfn.mapSet
meh_alias meh_map_get, mehfn.mapGet
meh_alias meh_map_delete, mehfn.mapDelete
meh_alias meh_map_len, mehfn.mapLen
meh_alias meh_map_iter, mehfn.mapIter
meh_alias meh_map_retain, mehfn.mapRetain
meh_alias meh_map_release, mehfn.mapRelease
