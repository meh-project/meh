ENTRY(_start)

SECTIONS
{
	. = 0x200000;
	.text : { KEEP(*(.text._start)) *(.text*) }
	.rodata : { *(.rodata*) }
	.data : { *(.data*) }
	.bss :
	{
		*(.bss*)
		*(COMMON)
		__meh_heap_start = .;
		. += 0x1000;
		__meh_heap_end = .;
	}
}
