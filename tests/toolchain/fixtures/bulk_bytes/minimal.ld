ENTRY(_start)
SECTIONS
{
	. = 0x40080000;
	.text : { *(.text*) }
	.rodata : { *(.rodata*) }
	.data : { *(.data*) }
	.bss : {
		*(.bss*) *(COMMON)
		. = ALIGN(16);
		__meh_heap_start = .;
		. += 0x1000;
		__meh_heap_end = .;
	}
}
