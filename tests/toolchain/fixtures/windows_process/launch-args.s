.text
.globl child_arguments
child_arguments:
	leaq arguments(%rip), %rax
	retq
.globl child_environment_entries
child_environment_entries:
	leaq environment_entries(%rip), %rax
	retq
.globl child_environment_expected
child_environment_expected:
	leaq environment_expected(%rip), %rax
	retq
.section .rdata,"dr"
.p2align 3
arguments:
	.quad name, empty, trailing, quotes, unicode
name:
	.byte 90,0,58,0,92,0,116,0,111,0,111,0,108,0,32,0,234,150,46,0,101,0,120,0,101,0,0,0
empty:
	.byte 0,0
trailing:
	.byte 97,0,32,0,98,0,9,0,92,0,92,0,0,0
quotes:
	.byte 98,0,92,0,92,0,34,0,99,0,34,0,0,0
unicode:
	.byte 92,0,62,216,234,221,0,0
.p2align 3
environment_entries:
	.quad env_z, env_prefix, env_old, env_wide, env_a, env_drive
env_old:
	.byte 65,0,61,0,48,0,0,0
environment_expected:
env_drive:
	.byte 61,0,67,0,58,0,61,0,67,0,58,0,92,0,116,0,109,0,112,0,0,0
env_a:
	.byte 97,0,61,0,50,0,0,0
env_prefix:
	.byte 65,0,48,0,61,0,51,0,0,0
env_z:
	.byte 90,0,61,0,49,0,0,0
env_wide:
	.byte 197,0,61,0,52,0,0,0,0,0
