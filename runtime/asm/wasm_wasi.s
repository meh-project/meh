.text

// Direct WASI Preview 1 adapters. The Meh runtime passes 64-bit values even
// on wasm32; these wrappers narrow pointers and lengths, construct the one
// element iovec required by fd_read/fd_write, and return either a byte count
// or the negative WASI errno expected by syscall_wasm32.meh.
.functype fd_read (i32, i32, i32, i32) -> (i32)
.import_module fd_read, wasi_snapshot_preview1
.import_name fd_read, fd_read
.functype fd_write (i32, i32, i32, i32) -> (i32)
.import_module fd_write, wasi_snapshot_preview1
.import_name fd_write, fd_write
.functype fd_close (i32) -> (i32)
.import_module fd_close, wasi_snapshot_preview1
.import_name fd_close, fd_close
.globaltype __stack_pointer, i32

.globl meh_wasi_read
.type meh_wasi_read,@function
meh_wasi_read:
	.functype meh_wasi_read (i64, i64, i64) -> (i64)
	.local i32, i32, i32, i32, i32
	local.get 0
	i32.wrap_i64
	local.set 3
	local.get 1
	i32.wrap_i64
	local.set 4
	local.get 2
	i32.wrap_i64
	local.set 5
	global.get __stack_pointer
	i32.const 16
	i32.sub
	local.set 6
	local.get 6
	local.get 4
	i32.store 0
	local.get 6
	i32.const 4
	i32.add
	local.get 5
	i32.store 0
	local.get 3
	local.get 6
	i32.const 1
	local.get 6
	i32.const 8
	i32.add
	call fd_read
	local.set 7
	local.get 7
	if
		local.get 7
		i64.extend_i32_s
		i64.const -1
		i64.mul
		return
	end_if
	local.get 6
	i32.load 8
	i64.extend_i32_u
	end_function

.globl meh_wasi_write
.type meh_wasi_write,@function
meh_wasi_write:
	.functype meh_wasi_write (i64, i64, i64) -> (i64)
	.local i32, i32, i32, i32, i32
	local.get 0
	i32.wrap_i64
	local.set 3
	local.get 1
	i32.wrap_i64
	local.set 4
	local.get 2
	i32.wrap_i64
	local.set 5
	global.get __stack_pointer
	i32.const 16
	i32.sub
	local.set 6
	local.get 6
	local.get 4
	i32.store 0
	local.get 6
	i32.const 4
	i32.add
	local.get 5
	i32.store 0
	local.get 3
	local.get 6
	i32.const 1
	local.get 6
	i32.const 8
	i32.add
	call fd_write
	local.set 7
	local.get 7
	if
		local.get 7
		i64.extend_i32_s
		i64.const -1
		i64.mul
		return
	end_if
	local.get 6
	i32.load 8
	i64.extend_i32_u
	end_function

.globl meh_wasi_close
.type meh_wasi_close,@function
meh_wasi_close:
	.functype meh_wasi_close (i64) -> (i64)
	.local i32
	local.get 0
	i32.wrap_i64
	call fd_close
	local.set 1
	local.get 1
	if
		local.get 1
		i64.extend_i32_s
		i64.const -1
		i64.mul
		return
	end_if
	i64.const 0
	end_function
