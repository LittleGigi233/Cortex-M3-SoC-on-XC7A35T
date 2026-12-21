/* Uploadable Cortex-M3 application: linked for ITCM at APP_BASE = 0x4000,
   leaving the first 16 KiB for the resident bootloader. */
ENTRY(Reset_Handler)

MEMORY
{
    ITCM (rx)  : ORIGIN = 0x00004000, LENGTH = 48K
    DTCM (rwx) : ORIGIN = 0x20000000, LENGTH = 64K
}

SECTIONS
{
    .text :
    {
        KEEP(*(.vectors))
        *(.text*)
        *(.rodata*)
        . = ALIGN(4);
    } > ITCM

    .data :
    {
        __data_start = .;
        *(.data*)
        . = ALIGN(4);
        __data_end = .;
    } > DTCM AT > ITCM
    __data_load = LOADADDR(.data);

    .bss (NOLOAD) :
    {
        __bss_start = .;
        *(.bss*)
        *(COMMON)
        . = ALIGN(4);
        __bss_end = .;
    } > DTCM

    __stack_top = ORIGIN(DTCM) + LENGTH(DTCM);

    /DISCARD/ :
    {
        *(.ARM.exidx*)
        *(.comment)
    }
}
