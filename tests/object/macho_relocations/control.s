.build_version macos, 11, 0
.section __TEXT,__text,regular,pure_instructions
.p2align 2
.globl _call, _address_addend, _address_minus, _address_got, _tls_address, _branch_addend
Lentry:
_call:
 stp x29, x30, [sp, #-16]!
 mov x29, sp
 bl _callee
 adrp x9, _values@PAGE
 add x9, x9, _values@PAGEOFF
 ldr w9, [x9]
 add w0, w0, w9
 ldp x29, x30, [sp], #16
 ret
_address_addend:
 adrp x0, _values@PAGE+4104
 add x0, x0, _values@PAGEOFF+4104
 ret
_address_got:
 adrp x0, _values@GOTPAGE
 ldr x0, [x0, _values@GOTPAGEOFF]
 ret
_tls_address:
 stp x29, x30, [sp, #-16]!
 mov x29, sp
 adrp x0, _tls@TLVPPAGE
 ldr x0, [x0, _tls@TLVPPAGEOFF]
 ldr x1, [x0]
 blr x1
 ldp x29, x30, [sp], #16
 ret
_branch_addend:
 b _jump_target+4
.section __DATA,__data
.p2align 3
.globl _pointer, _diff64, _diff32, _got_relative
_pointer: .quad _values+8
_diff64: .quad _values-_call+4
_diff32: .long _values-_call+4
_got_relative: .long _values@GOT-.
.section __DWARF,__debug_addr,regular,debug
.long 12
.short 5
.byte 8,0
.quad Lentry
.section __TEXT,__negative,regular,pure_instructions
.p2align 2
_address_minus:
 adrp x0, _values@PAGE
 add x0, x0, _values@PAGEOFF
 sub x0, x0, #8
 ret
.subsections_via_symbols
