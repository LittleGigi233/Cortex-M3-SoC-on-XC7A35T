ENTRY(Reset_Demo)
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
    } > ITCM
    /DISCARD/ : { *(.ARM.exidx*) *(.comment) }
}
