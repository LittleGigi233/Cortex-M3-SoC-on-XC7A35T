/* Tiny uploadable test application for bootloader RTL verification.
 * It is linked at 0x4000, prints a distinctive string through AXI UART Lite,
 * then sets an alternating LED pattern. Deliberately has no startup libc. */
    .syntax unified
    .cpu cortex-m3
    .thumb

    .section .vectors, "a", %progbits
    .align 2
g_vectors:
    .word 0x20010000
    .word Reset_Demo
    .word Default_Demo
    .word Default_Demo
    .word Default_Demo
    .word Default_Demo
    .word Default_Demo
    .word 0
    .word 0
    .word 0
    .word 0
    .word Default_Demo
    .word Default_Demo
    .word 0
    .word Default_Demo
    .word Default_Demo

    .section .text.demo, "ax", %progbits
    .align 2
    .global Reset_Demo
    .thumb_func
Reset_Demo:
    ldr r0, =0x40600004     /* AXI UART Lite TX FIFO */
    ldr r1, =0x40600008     /* AXI UART Lite status */
    ldr r2, =demo_message
next_char:
    ldrb r3, [r2], #1
    cmp r3, #0
    beq demo_done
wait_tx:
    ldr r4, [r1]
    tst r4, #8              /* TX FIFO full */
    bne wait_tx
    str r3, [r0]
    b next_char
demo_done:
    ldr r0, =0x40000000     /* AXI GPIO channel 1: LEDs */
    movs r1, #0xAA
    str r1, [r0]
forever:
    b forever
    .ltorg
demo_message:
    .asciz "UPLOAD DEMO OK\r\n"

    .align 2
    .thumb_func
Default_Demo:
    b Default_Demo
