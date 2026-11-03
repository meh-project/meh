.intel_syntax noprefix
.build_version macos, 15, 0
.text
.globl _read_value, _address, _call_value, _got_value, _got_address, _tls_value, _signed1, _signed2, _signed4
_read_value:
mov rax, qword ptr [rip + _value]
ret
_address:
lea rax, [rip + _value]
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
_signed1:
add qword ptr [rip + _counter], 1
ret
_signed2:
mov word ptr [rip + _short_value], 1234
ret
_signed4:
mov dword ptr [rip + _int_value], 5678
ret
.data
.globl _pointer, _negative_pointer, _difference, _difference32
_pointer:
.quad _value + 8
_negative_pointer:
.quad _value - 8
_difference:
.quad _pointer - _read_value + 7
_difference32:
.long _pointer - _read_value - 7
.globl _weak_value, _zero_value
.weak_definition _weak_value
_weak_value:
.quad 42
.private_extern _hidden_value
_hidden_value:
.quad 19
.zerofill __DATA,__bss,_zero_value,32,3
.subsections_via_symbols
