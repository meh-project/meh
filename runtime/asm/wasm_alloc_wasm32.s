.text

// WASM has no stable Unix mmap ABI. Allocate whole linear-memory pages per
// request using memory.grow. Page zero is reserved because the Meh runtime
// uses address zero as nil. This is deliberately conservative: free is a
// no-op, and allocation failure is reported as address zero. The runtime's
// raw allocation header remains inside the returned pages.
.globl meh_wasm_malloc
.type meh_wasm_malloc,@function
meh_wasm_malloc:
	.functype meh_wasm_malloc (i64) -> (i64)
	.local i32
	// Round the requested byte count up to a WebAssembly page.
	local.get 0
	i64.const 65535
	i64.add
	i64.const 16
	i64.shr_u
	i32.wrap_i64
	i32.const 1
	i32.add
	memory.grow 0
	local.set 1
	block
		local.get 1
		i32.const -1
		i32.eq
		br_if 0
		local.get 1
		i32.const 1
		i32.add
		i64.extend_i32_u
		i64.const 16
		i64.shl
		return
	end_block
	i64.const 0
	end_function

.globl meh_wasm_free
.type meh_wasm_free,@function
meh_wasm_free:
	.functype meh_wasm_free (i64) -> ()
	end_function
