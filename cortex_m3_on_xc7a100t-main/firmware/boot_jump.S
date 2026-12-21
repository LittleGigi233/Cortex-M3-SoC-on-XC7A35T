/* Assembly trampoline: leave the bootloader and enter an application image. */
    .syntax unified
    .cpu cortex-m3
    .thumb

    .section .text.jump_to_app, "ax", %progbits
    .align 2
    .global jump_to_app
    .thumb_func
    .type jump_to_app, %function
/* r0 = application initial MSP, r1 = reset vector (Thumb), r2 = vector base */
jump_to_app:
    ldr r3, =0xE000ED08       /* Cortex-M3 vector table offset register */
    str r2, [r3]
    dsb sy
    isb sy
    msr msp, r0
    bx r1
    .size jump_to_app, . - jump_to_app
