.intel_syntax noprefix
.build_version macos, 15, 0
.text
.globl _read_value, _address, _negative_address, _call_value, _got_value, _got_address, _tls_value
.globl _local_path, _cross_path, _unused_path, _other_path, _branch_addend
.globl _call_result
.globl _negative1, _negative2, _negative4
_read_value:
Lentry:
mov rax, qword ptr [rip + _value]
ret
_address:
lea rax, [rip + _value + 8]
ret
_negative_address:
lea rax, [rip + _value - 8]
ret
_negative1:
lea rax,[rip+_value-1]
ret
_negative2:
lea rax,[rip+_value-2]
ret
_negative4:
lea rax,[rip+_value-4]
ret
_call_value:
jmp _provider
_got_value:
mov rax, qword ptr [rip + _value@GOTPCREL]
mov rax, qword ptr [rax]
ret
_got_address:
lea rax, [rip + _value@GOTPCREL]
ret
_tls_value:
push rbp
mov rbp, rsp
mov rdi, qword ptr [rip + _tls@TLVP]
call qword ptr [rdi]
mov rax, qword ptr [rax]
pop rbp
ret
_local_path:
jmp Lreturn
.space 127,0
Lreturn:
mov eax, 42
ret
_cross_path:
jmp _other_path
.space 2,0
_unused_path:
mov eax, 99
ret
_other_path:
mov eax, 87
ret
_branch_addend:
jmp _jump_target+4
_call_result:
push rbp
mov rbp,rsp
call _provider
pop rbp
ret
.globl _immediate_value
_immediate_value:
movabs rax,4294967296
test rax,-2147483648
je Limmediate_bad
add rax,-1
add rax,-2147483648
xor rax,-1
cmp rax,-2147483648
jne Limmediate_bad
test rax,-2147483648
je Limmediate_bad
ret
Limmediate_bad:
movabs rax,-1
ret
.globl _shift_value
_shift_value:
movabs rax,-8
sar rax,1
shr rax,2
rol rax,2
ror rax,2
mov ecx,63
shl rax,cl
sar rax,cl
mov ecx,64
cmp rax,-1
ror rax,cl
jne Lshift_bad
jb Lshift_bad
cmp rax,-1
jne Lshift_bad
movabs rax,0
cmp rax,1
ror rax,64
jae Lshift_bad
je Lshift_bad
cmp rax,0
jne Lshift_bad
movabs rax,-1
mov ecx,65
rcl rax,cl
jae Lshift_bad
cmp rax,-2
jne Lshift_bad
cmp rax,-1
rcr rax,cl
jb Lshift_bad
cmp rax,-1
jne Lshift_bad
shr rax,255
cmp rax,1
jne Lshift_bad
movabs rax,-1
ret
Lshift_bad:
movabs rax,0
ret
.data
.globl _pointer, _negative_pointer, _difference, _difference32, _got_relative
_pointer:
.quad _value+8
_negative_pointer:
.quad _value-8
_difference:
.quad _pointer-_read_value+7
_difference32:
.long _pointer-_read_value-7
_got_relative:
.long _value@GOTPCREL
.globl _weak_value, _zero_value
.weak_definition _weak_value
_weak_value:
.quad 42
.private_extern _hidden_value
_hidden_value:
.quad 19
.zerofill __DATA,__bss,_zero_value,32,3
.section __DWARF,__debug_addr,regular,debug
.long 12
.short 5
.byte 8,0
.quad Lentry
.section __TEXT,__entry,regular,pure_instructions
.globl _local_sections, _local_address
_local_sections:
jmp Lcode
_local_address:
lea rax,[rip+Lvalue-1]
ret
.section __TEXT,__local,regular,pure_instructions
Lcode:
mov eax,43
ret
.section __DATA,__local_data
.p2align 3
Lvalue:
.quad 123
.globl _absolute_pointer
_absolute_pointer:
.quad Lcode
.subsections_via_symbols
