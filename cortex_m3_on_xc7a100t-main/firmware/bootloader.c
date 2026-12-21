/*
 * EGO1 Cortex-M3 resident UART bootloader.
 *
 * The bootloader occupies the first 16 KiB of ITCM and is initialized by the
 * FPGA bitstream. On reset it offers a short upload window on the existing
 * AXI UART Lite (COM3, 115200 8N1), then runs the application at APP_BASE.
 *
 * Upload protocol (all multibyte integers are little-endian):
 *   host -> 'U'                         enter upload mode
 *   boot -> 0x06 (ACK)
 *   host -> "BOOT" | u32 length | u32 IEEE CRC-32(payload)
 *   boot -> 0x06 (ACK)
 *   host -> payload (raw linked-at-APP_BASE .bin)
 *   boot -> 0x06 on success and jumps to the new application
 *           0x15 on CRC, length, timeout, or vector-table error
 *
 * The application must be linked at APP_BASE = 0x00004000. Uploaded code is
 * stored in ITCM RAM and survives a logic reset, but not FPGA power loss or
 * reconfiguration. After power-up the copy embedded in the bitstream is back.
 */

#include <stdint.h>

#define GPIO_CH1_DATA (*(volatile uint32_t *)0x40000000u)
#define UART_RX_FIFO  (*(volatile uint32_t *)0x40600000u)
#define UART_TX_FIFO  (*(volatile uint32_t *)0x40600004u)
#define UART_STATUS   (*(volatile uint32_t *)0x40600008u)

#define SYST_CSR      (*(volatile uint32_t *)0xE000E010u)
#define SYST_RVR      (*(volatile uint32_t *)0xE000E014u)
#define SYST_CVR      (*(volatile uint32_t *)0xE000E018u)

#define CORE_CLOCK_HZ     40000000u
#define APP_BASE          0x00004000u
#define ITCM_END          0x00010000u
#define APP_MAX_BYTES     (ITCM_END - APP_BASE)
#define APP_MIN_BYTES     8u
#define BOOT_PROTOCOL_ACK 0x06u
#define BOOT_PROTOCOL_NAK 0x15u

#ifndef BOOT_WAIT_MS
#define BOOT_WAIT_MS 2000u
#endif

static volatile uint32_t boot_ticks;

void SysTick_Handler(void)
{
    boot_ticks++;
}

void Default_Handler(void)
{
    for (;;) {
        __asm__ volatile ("wfi");
    }
}

extern void __attribute__((noreturn)) jump_to_app(uint32_t stack_top, uint32_t reset_vector, uint32_t vector_base);
extern char __stack_top;

static void systick_init(void)
{
    SYST_RVR = (CORE_CLOCK_HZ / 1000u) - 1u;
    SYST_CVR = 0u;
    SYST_CSR = 0x07u;
}

static void uart_putc(uint8_t c)
{
    while ((UART_STATUS & 0x08u) != 0u) {
    }
    UART_TX_FIFO = c;
}

#ifndef BOOT_SILENT
static void uart_puts(const char *s)
{
    while (*s != '\0') {
        uart_putc((uint8_t)*s++);
    }
}
#define boot_log(s) uart_puts(s)
#else
/* Simulation-only builds can suppress banner text to keep RTL runs short. */
#define boot_log(s) ((void)0)
#endif

static int uart_try_getc(void)
{
    if ((UART_STATUS & 0x01u) == 0u) {
        return -1;
    }
    return (int)(UART_RX_FIFO & 0xFFu);
}

static int uart_getc_timeout(uint32_t timeout_ms)
{
    uint32_t start = boot_ticks;

    for (;;) {
        int c = uart_try_getc();
        if (c >= 0) {
            return c;
        }
        if ((uint32_t)(boot_ticks - start) >= timeout_ms) {
            return -1;
        }
    }
}

static uint32_t crc32_update(uint32_t crc, uint8_t data)
{
    uint32_t i;

    crc ^= (uint32_t)data;
    for (i = 0u; i < 8u; i++) {
        if ((crc & 1u) != 0u) {
            crc = (crc >> 1) ^ 0xEDB88320u;
        } else {
            crc >>= 1;
        }
    }
    return crc;
}

static uint32_t read_u32_le(const uint8_t *p)
{
    return (uint32_t)p[0]
         | ((uint32_t)p[1] << 8)
         | ((uint32_t)p[2] << 16)
         | ((uint32_t)p[3] << 24);
}

static int valid_application(void)
{
    uint32_t sp = *(volatile uint32_t *)(APP_BASE + 0u);
    uint32_t reset = *(volatile uint32_t *)(APP_BASE + 4u);

    if ((sp & 0x00000003u) != 0u) {
        return 0;
    }
    if ((sp < 0x20000008u) || (sp > 0x20010000u)) {
        return 0;
    }
    if ((reset & 1u) == 0u) {
        return 0;
    }
    if ((reset < (APP_BASE | 1u)) || (reset >= (ITCM_END | 1u))) {
        return 0;
    }
    return 1;
}

static void __attribute__((noreturn)) start_application(void)
{
    uint32_t stack_top;
    uint32_t reset_vector;

    if (!valid_application()) {
        boot_log("\r\n[BOOT] No valid application. Waiting for upload.\r\n");
        for (;;) {
            __asm__ volatile ("wfi");
        }
    }

    stack_top = *(volatile uint32_t *)(APP_BASE + 0u);
    reset_vector = *(volatile uint32_t *)(APP_BASE + 4u);
    boot_log("\r\n[BOOT] Starting application.\r\n");
    SYST_CSR = 0u;
    SYST_CVR = 0u;
    __asm__ volatile ("dsb sy\n\tisb sy" ::: "memory");
    jump_to_app(stack_top, reset_vector, APP_BASE);
}

static void __attribute__((noreturn)) upload_failed(void)
{
    uart_putc(BOOT_PROTOCOL_NAK);
    boot_log("\r\n[BOOT] Upload failed. Press RST and retry.\r\n");
    for (;;) {
        __asm__ volatile ("wfi");
    }
}

static void __attribute__((noreturn)) receive_application(void)
{
    uint8_t header[12];
    uint32_t i;
    uint32_t length;
    uint32_t expected_crc;
    uint32_t crc = 0xFFFFFFFFu;
    uint32_t word = 0u;

    for (i = 0u; i < sizeof(header); i++) {
        int c = uart_getc_timeout(3000u);
        if (c < 0) {
            upload_failed();
        }
        header[i] = (uint8_t)c;
    }

    if (header[0] != 'B' || header[1] != 'O' ||
        header[2] != 'O' || header[3] != 'T') {
        upload_failed();
    }
    length = read_u32_le(&header[4]);
    expected_crc = read_u32_le(&header[8]);
    if (length < APP_MIN_BYTES || length > APP_MAX_BYTES) {
        upload_failed();
    }

    /* Header accepted; ask the host to send the raw application image. */
    uart_putc(BOOT_PROTOCOL_ACK);

    for (i = 0u; i < length; i++) {
        int c = uart_getc_timeout(2000u);
        uint32_t shift;
        if (c < 0) {
            upload_failed();
        }
        crc = crc32_update(crc, (uint8_t)c);
        shift = (i & 3u) * 8u;
        word |= ((uint32_t)(uint8_t)c) << shift;
        if ((i & 3u) == 3u) {
            *(volatile uint32_t *)(APP_BASE + (i & ~3u)) = word;
            word = 0u;
        }
    }
    if ((length & 3u) != 0u) {
        *(volatile uint32_t *)(APP_BASE + (length & ~3u)) = word;
    }
    crc = ~crc;

    if (crc != expected_crc) {
        upload_failed();
    }
    __asm__ volatile ("dsb sy\n\tisb sy" ::: "memory");
    if (!valid_application()) {
        upload_failed();
    }

    /* Success: acknowledge the complete image, then enter it. */
    uart_putc(BOOT_PROTOCOL_ACK);
    start_application();
}

int main(void)
{
    uint32_t start;

    /* Keep the LEDs off while waiting for an upload. */
    GPIO_CH1_DATA = 0x00u;
    systick_init();
    boot_log("\r\n[BOOT] EGO1 Cortex-M3 UART bootloader v1.0\r\n");
    boot_log("[BOOT] Send U within 2 s to upload; otherwise run the stored app.\r\n");

    start = boot_ticks;
    while ((uint32_t)(boot_ticks - start) < BOOT_WAIT_MS) {
        int c = uart_try_getc();
        if (c == 'U' || c == 'u') {
            uart_putc(BOOT_PROTOCOL_ACK);
            receive_application();
        }
        __asm__ volatile ("wfi");
    }

    start_application();
}
