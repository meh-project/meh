.build_version macos, 11, 0
.text
.globl _jump_target
.p2align 2
_jump_target:
 movz w0, #99
 ret
.subsections_via_symbols
