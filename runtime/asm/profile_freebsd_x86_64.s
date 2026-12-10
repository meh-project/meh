.text
.globl meh_profile_install
.weak meh_profile_install
.type meh_profile_install,@function
meh_profile_install:
	movl $-1, %eax
	retq
.size meh_profile_install, .-meh_profile_install
.globl meh_profile_disable
.weak meh_profile_disable
.type meh_profile_disable,@function
meh_profile_disable:
	retq
.size meh_profile_disable, .-meh_profile_disable
