SECTIONS {
 . = 0x1000;
 .text : { *(.text .text.*) *(.rodata .rodata.*) }
 . = ALIGN(0x1000);
 .data : { *(.data .data.*) BYTE(0); . = ALIGN(16); *(.bss .bss.*) *(COMMON) }
 .eh_frame : { *(.eh_frame) }
 /DISCARD/ : { *(.note*) *(.comment) }
}
