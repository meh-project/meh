ENTRY(_start)
PHDRS { text PT_LOAD FLAGS(5); data PT_LOAD FLAGS(6); stack PT_GNU_STACK FLAGS(6); }
SECTIONS {
 . = 0x400000;
 .text : { KEEP(*(.text._start)) *(.text*) } :text
 . = ALIGN(0x1000);
 .data : { *(.data*) } :data
 .bss (NOLOAD) : { *(.bss*) *(COMMON) . = ALIGN(8); __meh_heap_start = .; . += 32; __meh_heap_end = .; } :data
}
