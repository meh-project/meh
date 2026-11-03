.text
.globl meh_runtime_errno
.type meh_runtime_errno,@function
meh_runtime_errno:
	b __error
.size meh_runtime_errno, .-meh_runtime_errno
