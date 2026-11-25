.text
.globl _dead_code, _main
_dead_code: retq
_main:
	cmpb $73, _payload(%rip)
	jne Lwrong
	cmpw $0x1249, _payload(%rip)
	jne Lwrong
	cmpl $0x12341249, _payload(%rip)
	jne Lwrong
	cmpq $42, _payload+8(%rip)
	jne Lwrong
	cmpb $59, Llocal(%rip)
	jne Lwrong
	movq _pointer(%rip), %rax
	cmpq $42, (%rax)
	jne Lwrong
	leaq _main(%rip), %rcx
	movq _difference(%rip), %rax
	cmpq $42, (%rcx,%rax)
	jne Lwrong
	movq _local_difference(%rip), %rax
	cmpb $59, (%rcx,%rax)
	jne Lwrong
	xorl %eax, %eax
	retq
Lwrong:
	movl $1, %eax
	retq

.data
.p2align 3
.globl _dead_data, _payload, _pointer, _difference, _local_difference
_dead_data: .quad 0
_payload: .quad 0x12341249, 42
_pointer: .quad _payload+8
_difference: .quad _payload+8-_main
_local_difference: .quad Llocal-_main

.section __DATA,__local
Llocal: .byte 59
.subsections_via_symbols
