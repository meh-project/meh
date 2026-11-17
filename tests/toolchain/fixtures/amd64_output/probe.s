.text
.macro entry name,target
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
 mov moving_top(%rip),%rsp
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
entry run_output,output.RunOutput
entry run_values,output.OutputValues
entry run_exit,output.OutputExit
entry run_stack_bytes,output_stack_bytes
entry run_c_renderer,output_c_renderer
entry run_arguments,output_arguments
entry run_environment,output_environment
entry run_registry,output_registry
entry run_time,output_time
entry run_bytes,output_bytes
entry run_calendar,output_calendar
entry run_descriptor_gate,output_descriptor_gate
entry run_embedded,output_embedded
entry run_profile,output_profile
entry run_crypto,output_crypto
entry run_records,output_records
entry run_channels,output_channels
.section .note.GNU-stack,"",@progbits
