	.text
	.align 2
	.global _start
	.type _start, %function
_start:
	mrs x0, cpacr_el1
	orr x0, x0, #(3 << 20)
	msr cpacr_el1, x0
	isb
	// Map the 1 GiB RAM block as normal memory. With the MMU off, QEMU's
	// Device-memory attributes reject unaligned accesses from LLVM byte loops.
	ldr x0, =bulk_test_table
	ldr x1, =0x40000701
	str x1, [x0, #8]
	msr ttbr0_el1, x0
	mov x0, #0xff
	msr mair_el1, x0
	ldr x0, =0x803519
	msr tcr_el1, x0
	dsb ishst
	tlbi vmalle1
	dsb ish
	isb
	mrs x0, sctlr_el1
	orr x0, x0, #1
	msr sctlr_el1, x0
	isb
	ldr x0, =bulk_test_stack_end
	mov sp, x0
	bl mehfn.KernelMain
	mov x0, #3
	b bulkTestFinish

	.global bulkTestFinish
	.type bulkTestFinish, %function
bulkTestFinish:
	sub sp, sp, #16
	mov x2, #0x26
	movk x2, #2, lsl #16
	stp x2, x0, [sp]
	mov x1, sp
	mov x0, #0x20
	hlt #0xf000
1:
	b 1b

	.bss
	.balign 4096
bulk_test_table:
	.skip 4096
	.balign 16
bulk_test_stack:
	.skip 16384
bulk_test_stack_end:
