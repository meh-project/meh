# Force arithmetic imm8 fixups to their full-width forms using assembler
# relaxation. The absolute values are supplied only after the instructions.
.text
addw $Lpositive, %r9w
orw $Lnegative, %r9w
adcw $Lpositive, %r9w
sbbw $Lnegative, %r9w
andw $Lpositive, %r9w
subw $Lnegative, %r9w
xorw $Lpositive, %r9w
cmpw $Lnegative, %r9w
testw $Lpositive, %r9w
addl $Lpositive, %r9d
orl $Lnegative, %r9d
adcl $Lpositive, %r9d
sbbl $Lnegative, %r9d
andl $Lpositive, %r9d
subl $Lnegative, %r9d
xorl $Lpositive, %r9d
cmpl $Lnegative, %r9d
testl $Lpositive, %r9d
addq $Lpositive, %r9
orq $Lnegative, %r9
adcq $Lpositive, %r9
sbbq $Lnegative, %r9
andq $Lpositive, %r9
subq $Lnegative, %r9
xorq $Lpositive, %r9
cmpq $Lnegative, %r9
testq $Lpositive, %r9
# The generic ModRM form is also legal for accumulator registers.
addw $Lpositive, %ax
orl $Lnegative, %eax
cmpq $Lpositive, %rax
.set Lpositive, 1
.set Lnegative, -1
