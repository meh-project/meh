.text
.p2align 2
.globl _meh_raw_symbol_external
_meh_raw_symbol_external:
	adrp x9, _meh_raw_symbol_fixture@PAGE
	add x9, x9, _meh_raw_symbol_fixture@PAGEOFF
	str x0, [x9]
	ret
.data
.p2align 3
.globl _meh_raw_symbol_fixture
_meh_raw_symbol_fixture:
	.quad 19
