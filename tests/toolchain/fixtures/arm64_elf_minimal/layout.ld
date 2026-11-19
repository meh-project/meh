ENTRY(_start)

SECTIONS
{
	. = 0x200000;
	.text : { *(.text.start) *(.text*) }
	. = ALIGN(0x10000);
	.rodata : { *(.rodata*) }
	. = ALIGN(0x10000);
	.data : { *(.data*) }
	.bss (NOLOAD) :
	{
		*(.bss*)
		*(COMMON)
		. = ALIGN(16);
		__meh_heap_start = .;
		. += 0x4000;
		__meh_heap_end = .;
	}
}
