.text
# Preserve both GP and SSE result registers while switching to the caller's
# stationary host stack. Wide has one floating and one integer stack argument.
.macro EXPORT_PROBE name,target,wide=0
.globl \name
.type \name,@function
\name:
 push %rbp
 push %rbx
 push %r12
 push %r13
 push %r14
 push %r15
 mov %rsp,host_sp(%rip)
 mov %rsp,%r11
 mov moving_top(%rip),%rsp
.if \wide
 push 64(%r11)
 push 56(%r11)
.endif
 xor %ebp,%ebp
 call \target
 mov host_sp(%rip),%rsp
 pop %r15
 pop %r14
 pop %r13
 pop %r12
 pop %rbx
 pop %rbp
 ret
.size \name,.-\name
.endm
EXPORT_PROBE run_export_pair,recursion.ExportPair
EXPORT_PROBE run_export_wide,recursion.ExportWide,1
EXPORT_PROBE run_export_memory,check_export_memory
EXPORT_PROBE run_export_fp,recursion.ExportFloatPair
