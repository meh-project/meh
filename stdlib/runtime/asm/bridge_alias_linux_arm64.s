.text
.globl meh_alloc
.type meh_alloc,%function
meh_alloc:
	b mehfn.classAlloc
.globl meh_alloc_bytes
.type meh_alloc_bytes,%function
meh_alloc_bytes:
	b malloc
.globl meh_retain
.type meh_retain,%function
meh_retain:
	b mehfn.retain
.globl meh_release
.type meh_release,%function
meh_release:
	b mehfn.release
.globl meh_chan_new
.type meh_chan_new,%function
meh_chan_new:
	b mehfn.chanNew
.globl meh_str_new
.type meh_str_new,%function
meh_str_new:
	b mehfn.strNew
.globl meh_str_from_cstring
.type meh_str_from_cstring,%function
meh_str_from_cstring:
	b mehfn.strFromCstring
.globl meh_list_new
.type meh_list_new,%function
meh_list_new:
	b mehfn.listNew
.globl meh_map_new
.type meh_map_new,%function
meh_map_new:
	b mehfn.mapNew
.globl meh_map_set
.type meh_map_set,%function
meh_map_set:
	b mehfn.mapSet
.globl meh_map_get
.type meh_map_get,%function
meh_map_get:
	b mehfn.mapGet
.globl meh_map_delete
.type meh_map_delete,%function
meh_map_delete:
	b mehfn.mapDelete
.globl meh_map_len
.type meh_map_len,%function
meh_map_len:
	b mehfn.mapLen
.globl meh_map_iter
.type meh_map_iter,%function
meh_map_iter:
	b mehfn.mapIter
.globl meh_map_retain
.type meh_map_retain,%function
meh_map_retain:
	b mehfn.mapRetain
.globl meh_map_release
.type meh_map_release,%function
meh_map_release:
	b mehfn.mapRelease
