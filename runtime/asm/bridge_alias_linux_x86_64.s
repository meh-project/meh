.text
.globl meh_alloc
.type meh_alloc,@function
meh_alloc:
	jmp mehfn.classAlloc
.globl meh_alloc_bytes
.type meh_alloc_bytes,@function
meh_alloc_bytes:
	jmp malloc@PLT
.globl meh_retain
.type meh_retain,@function
meh_retain:
	jmp mehfn.retain
.globl meh_release
.type meh_release,@function
meh_release:
	jmp mehfn.release
.globl meh_chan_new
.type meh_chan_new,@function
meh_chan_new:
	jmp mehfn.chanNew
.globl meh_str_new
.type meh_str_new,@function
meh_str_new:
	jmp mehfn.strNew
.globl meh_str_from_cstring
.type meh_str_from_cstring,@function
meh_str_from_cstring:
	jmp mehfn.strFromCstring
.globl meh_list_new
.type meh_list_new,@function
meh_list_new:
	jmp mehfn.listNew
.globl meh_map_new
.type meh_map_new,@function
meh_map_new:
	jmp mehfn.mapNew
.globl meh_map_set
.type meh_map_set,@function
meh_map_set:
	jmp mehfn.mapSet
.globl meh_map_get
.type meh_map_get,@function
meh_map_get:
	jmp mehfn.mapGet
.globl meh_map_delete
.type meh_map_delete,@function
meh_map_delete:
	jmp mehfn.mapDelete
.globl meh_map_len
.type meh_map_len,@function
meh_map_len:
	jmp mehfn.mapLen
.globl meh_map_iter
.type meh_map_iter,@function
meh_map_iter:
	jmp mehfn.mapIter
.globl meh_map_retain
.type meh_map_retain,@function
meh_map_retain:
	jmp mehfn.mapRetain
.globl meh_map_release
.type meh_map_release,@function
meh_map_release:
	jmp mehfn.mapRelease
