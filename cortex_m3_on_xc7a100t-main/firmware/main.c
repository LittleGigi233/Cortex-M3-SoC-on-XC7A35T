/*
 * Bare-metal application for the EGO1 Cortex-M3 DesignStart SoC.
 *
 * Memory map supplied by the FPGA block design:
 *   ITCM   0x00000000..0x0000FFFF  (64 KiB, executable, initialized in bitstream)
 *   DTCM   0x20000000..0x2000FFFF  (64 KiB, data and stack)
 *   GPIO   0x40000000              (AXI GPIO channel 1 = D2_0..D2_7 LEDs, channel 2 = S0..S3)
 *   UART   0x40600000              (AXI UART Lite, 115200 8N1)
 *
 * The FPGA clock wizard produces a 40 MHz HCLK from the EGO1 100 MHz oscillator.
 * 40 MHz is deliberately conservative: 50 MHz on this -1 speed-grade xc7a35t
 * left -0.485 ns setup slack on the vendor ARM core's internal paths.
 */

#include <stdint.h>

#define GPIO_CH1_DATA (*(volatile uint32_t *)0x40000000u)
#define GPIO_CH2_DATA (*(volatile uint32_t *)0x40000008u)

#define UART_RX_FIFO  (*(volatile uint32_t *)0x40600000u)
#define UART_TX_FIFO  (*(volatile uint32_t *)0x40600004u)
#define UART_STATUS   (*(volatile uint32_t *)0x40600008u)

#define SYST_CSR      (*(volatile uint32_t *)0xE000E010u)
#define SYST_RVR      (*(volatile uint32_t *)0xE000E014u)
#define SYST_CVR      (*(volatile uint32_t *)0xE000E018u)

#define UART_TX_FIFO_FULL 0x08u
#define CORE_CLOCK_HZ     40000000u

#ifndef LED_FLOW_STEP_MS
#define LED_FLOW_STEP_MS 200u
#endif

static volatile uint32_t tick_ms;

void Default_Handler(void)
{
    for (;;) {
        __asm__ volatile ("wfi");
    }
}

void SysTick_Handler(void)
{
    tick_ms++;
}

static void systick_init(void)
{
    SYST_RVR = (CORE_CLOCK_HZ / 1000u) - 1u;
    SYST_CVR = 0u;
    SYST_CSR = 0x07u; /* processor clock, interrupt enabled, counter enabled */
}

static void delay_ms(uint32_t ms)
{
    tick_ms = 0u;
    while (tick_ms < ms) {
        __asm__ volatile ("wfi");
    }
}

static void uart_putc(char c)
{
    while ((UART_STATUS & UART_TX_FIFO_FULL) != 0u) {
        /* wait for space in the transmit FIFO */
    }
    UART_TX_FIFO = (uint32_t)(uint8_t)c;
}

static void uart_puts(const char *s)
{
    while (*s != '\0') {
        uart_putc(*s++);
    }
}

static void report_status(void)
{
    uint32_t key_state = GPIO_CH2_DATA & 0x0Fu;

    uart_puts("Hello World\r\n");
    uart_puts("EGO1 Cortex-M3 SoC | LED flow = D2_0 -> D2_7 | key state = ");
    uart_putc((char)('0' + ((key_state >> 3) & 1u)));
    uart_putc((char)('0' + ((key_state >> 2) & 1u)));
    uart_putc((char)('0' + ((key_state >> 1) & 1u)));
    uart_putc((char)('0' + (key_state & 1u)));
    uart_puts("\r\n");
}

int main(void)
{
    uint32_t led_pattern;
    uint32_t led_index;

    systick_init();
    led_pattern = 0x80u;            /* led[7] = D2_0 */
    GPIO_CH1_DATA = led_pattern;    /* start with one green LED on */

    /* Required UART greeting; also repeated after every complete LED sweep. */
    uart_puts("Hello World\r\n");

    for (;;) {
        /* One-hot running light: D2_0, D2_1, ... D2_7, then repeat.
           led[7:0] maps to D2_0..D2_7, hence the right shift. */
        for (led_index = 0u; led_index < 8u; led_index++) {
            GPIO_CH1_DATA = led_pattern;
            delay_ms(LED_FLOW_STEP_MS);
            led_pattern >>= 1;
            if (led_pattern == 0u) {
                led_pattern = 0x80u;
            }
        }
        report_status();
    }
}
