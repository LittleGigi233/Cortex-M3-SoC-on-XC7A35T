/*
 * Number-guessing game for the EGO1 Cortex-M3 SoC.
 *
 * This is the bare-metal C / UART version of the Python console program:
 *   - seven chances; enter a non-number and it does not consume a chance;
 *   - answer starts at 3.1415926941148646515486454156414;
 *   - entering 114, 514, 78, 91 as the first four numeric guesses activates
 *     the easter egg on the fifth numeric guess: answer becomes that guess;
 *   - larger -> “大了”, smaller -> “小了”, equal -> “答对了”;
 *   - after win/loss print the answer, wait for one UART key, then “游戏结束”.
 *
 * UART: AXI UART Lite at 0x40600000, 115200 8N1 (same COM3 as Hello World).
 * Unlike the desktop Python version, input/output use UART instead of
 * input/print/msvcrt. Typed characters are echoed; Backspace edits a line;
 * CR, LF, or CRLF all end a line. As a convenience for simple Web serial tools
 * that send a number without any terminator, 500 ms of UART silence after at
 * least one character also submits the current line. No host OS/C library.
 */

#include <stdint.h>

#define UART_RX_FIFO (*(volatile uint32_t *)0x40600000u)
#define UART_TX_FIFO (*(volatile uint32_t *)0x40600004u)
#define UART_STATUS  (*(volatile uint32_t *)0x40600008u)

#define SYST_CSR (*(volatile uint32_t *)0xE000E010u)
#define SYST_RVR (*(volatile uint32_t *)0xE000E014u)
#define SYST_CVR (*(volatile uint32_t *)0xE000E018u)
#define CORE_CLOCK_HZ 40000000u
#define LINE_IDLE_MS 500u

static volatile uint32_t systick_ticks;

/* Symbols referenced by the shared startup.S vector table. This game does not
   need OS time, but uses the 1 ms SysTick interrupt as an input idle timer. */
void Default_Handler(void)
{
    for (;;) {
        __asm__ volatile ("wfi");
    }
}

void SysTick_Handler(void)
{
    systick_ticks++;
}

static void systick_init(void)
{
    SYST_RVR = (CORE_CLOCK_HZ / 1000u) - 1u;
    SYST_CVR = 0u;
    SYST_CSR = 0x07u;
}

static void uart_putc(char c)
{
    while ((UART_STATUS & 0x08u) != 0u) {
    }
    UART_TX_FIFO = (uint32_t)(uint8_t)c;
}

static void uart_puts(const char *s)
{
    while (*s != '\0') {
        uart_putc(*s++);
    }
}

static int uart_try_getc_raw(void)
{
    if ((UART_STATUS & 0x01u) == 0u) {
        return -1;
    }
    return (int)(UART_RX_FIFO & 0xFFu);
}

static int swallow_lf;

/* Non-blocking logical input. CRLF arrives as two bytes; consume LF after CR
   without treating it as the next key press or an empty second line. */
static int uart_try_getc_logical(void)
{
    for (;;) {
        int c = uart_try_getc_raw();
        if (c < 0) {
            return -1;
        }
        if (swallow_lf && c == '\n') {
            swallow_lf = 0;
            continue;
        }
        swallow_lf = 0;
        return c;
    }
}

/* Blocking logical input, used for the final "press any key". */
static char uart_getc_logical(void)
{
    for (;;) {
        int c = uart_try_getc_logical();
        if (c >= 0) {
            return (char)c;
        }
    }
}

static void read_line(char *buf, int capacity)
{
    int length = 0;
    uint32_t last_activity = systick_ticks;
    for (;;) {
        int got = uart_try_getc_logical();
        char c;
        if (got < 0) {
            /* No terminator from the host? If a nonempty line has gone quiet
               for half a second, treat that pause as the end of the line.
               This makes simple Web serial debuggers work with 行结束符=无. */
            if (length > 0 &&
                (uint32_t)(systick_ticks - last_activity) >= LINE_IDLE_MS) {
                uart_puts("\r\n");
                buf[length] = '\0';
                return;
            }
            continue;
        }
        c = (char)got;
        last_activity = systick_ticks;
        if (c == '\r' || c == '\n') {
            if (c == '\r') {
                swallow_lf = 1;
            }
            uart_putc('\r');
            uart_putc('\n');
            buf[length] = '\0';
            return;
        }
        if (c == '\b' || c == 0x7F) {
            if (length > 0) {
                length--;
                uart_puts("\b \b");
            }
            continue;
        }
        if (c >= ' ' && c <= '~' && length < capacity - 1) {
            buf[length++] = c;
            uart_putc(c);
        }
        /* Other control/non-ASCII bytes are ignored. */
    }
}

static int is_space(char c)
{
    return c == ' ' || c == '\t' || c == '\r' || c == '\n';
}

static int is_digit(char c)
{
    return c >= '0' && c <= '9';
}

/* Parse an ordinary decimal floating-point literal (optional sign, fraction
   and exponent) to double. No locale, heap or libc strtod is required. */
static int parse_double(const char *text, double *result)
{
    const char *p = text;
    double value = 0.0;
    double place;
    int negative = 0;
    int digits = 0;
    int exponent = 0;
    int exponent_negative = 0;

    while (is_space(*p)) p++;
    if (*p == '+' || *p == '-') {
        negative = (*p == '-');
        p++;
    }
    while (is_digit(*p)) {
        value = value * 10.0 + (double)(*p - '0');
        digits++;
        p++;
    }
    if (*p == '.') {
        p++;
        place = 0.1;
        while (is_digit(*p)) {
            value += (double)(*p - '0') * place;
            place *= 0.1;
            digits++;
            p++;
        }
    }
    if (digits == 0) {
        return 0;
    }
    if (*p == 'e' || *p == 'E') {
        int exp_digits = 0;
        p++;
        if (*p == '+' || *p == '-') {
            exponent_negative = (*p == '-');
            p++;
        }
        while (is_digit(*p)) {
            if (exponent < 1000) {
                exponent = exponent * 10 + (*p - '0');
            }
            exp_digits++;
            p++;
        }
        if (exp_digits == 0) {
            return 0;
        }
    }
    while (is_space(*p)) p++;
    if (*p != '\0') {
        return 0;
    }
    if (exponent > 400) exponent = 400;
    while (exponent-- > 0) {
        value = exponent_negative ? (value / 10.0) : (value * 10.0);
    }
    *result = negative ? -value : value;
    return 1;
}

/* The stored double is the nearest IEEE-754 value to the source literal; this
   is the same shortest decimal shown by Python's f"{answer}". */
#define INITIAL_ANSWER 3.1415926941148646515486454156414
#define INITIAL_ANSWER_TEXT "3.1415926941148647"
static double answer = INITIAL_ANSWER;
static char answer_text[80] = INITIAL_ANSWER_TEXT;
static double secret_sequence[4] = {114.0, 514.0, 78.0, 91.0};
static double history[5];
static int history_count;

static void reset_game_state(int *counts)
{
    const char *s = INITIAL_ANSWER_TEXT;
    int i = 0;

    *counts = 7;
    history_count = 0;
    answer = INITIAL_ANSWER;
    while (s[i] != '\0' && i < (int)sizeof(answer_text) - 1) {
        answer_text[i] = s[i];
        i++;
    }
    answer_text[i] = '\0';
}

/* A line containing only R or r restarts the whole game. Whitespace around it
   is allowed, so both "R\r\n" and a bare R submitted by the idle timer work. */
static int is_restart_line(const char *text)
{
    const char *p = text;
    while (is_space(*p)) p++;
    if (*p != 'R' && *p != 'r') return 0;
    p++;
    while (is_space(*p)) p++;
    return *p == '\0';
}

static int close_to_answer(double guess)
{
    double diff = guess - answer;
    if (diff < 0.0) diff = -diff;
    /* A tiny tolerance lets a UART user type the displayed rounded value on
       the first try while preserving the original game's equality intent. */
    return diff < 1e-12;
}

static void remember_input_as_answer(const char *text)
{
    const char *start = text;
    const char *end;
    int i = 0;
    int has_fraction_or_exponent = 0;

    while (is_space(*start)) start++;
    end = start;
    while (*end != '\0') end++;
    while (end > start && is_space(end[-1])) end--;
    if (start < end && *start == '+') start++;
    while (start < end && i < (int)sizeof(answer_text) - 3) {
        char c = *start++;
        answer_text[i++] = c;
        if (c == '.' || c == 'e' || c == 'E') has_fraction_or_exponent = 1;
    }
    if (!has_fraction_or_exponent) {
        answer_text[i++] = '.';
        answer_text[i++] = '0';
    }
    answer_text[i] = '\0';
}

int main(void)
{
    int counts = 7;
    char line[80];
    double guess;
    int restart_requested = 0;

    systick_init();
    uart_puts("\r\nEGO1 Cortex-M3 猜数字游戏\r\n");
    uart_puts("输入小数或整数后回车；答错扣一次机会，共 7 次。\r\n");
    uart_puts("也可直接发送数字：停止发送约0.5秒后自动提交。\r\n");
    uart_puts("猜数时发送 R 可重新开始；胜负后发送 R 也可重开。\r\n");
    for (;;) {
        reset_game_state(&counts);
        if (restart_requested) {
            uart_puts("游戏已重新开始，机会重新为 7 次。\r\n");
            restart_requested = 0;
        }
        while (counts > 0) {
            int easter_egg;

            uart_puts("请猜一个数: ");
            read_line(line, (int)sizeof(line));
            if (is_restart_line(line)) {
                restart_requested = 1;
                break;
            }
            if (!parse_double(line, &guess)) {
                uart_puts("请输入数字\r\n");
                continue;
            }

            if (history_count < 5) {
                history[history_count++] = guess;
            }
            easter_egg = (history_count == 5)
                      && (history[0] == secret_sequence[0])
                      && (history[1] == secret_sequence[1])
                      && (history[2] == secret_sequence[2])
                      && (history[3] == secret_sequence[3]);

            if (easter_egg) {
                answer = guess;
                remember_input_as_answer(line);
                uart_puts("答对了\r\n");
                break;
            } else if (close_to_answer(guess)) {
                uart_puts("答对了\r\n");
                break;
            } else if (guess > answer) {
                uart_puts("大了\r\n");
                counts--;
            } else {
                uart_puts("小了\r\n");
                counts--;
            }
        }
        if (restart_requested) {
            continue;
        }

        uart_puts("答案是: ");
        uart_puts(answer_text);
        uart_puts("\r\n");
        uart_puts("按任意键结束... (发送 R 可重新开始)\r\n");
        {
            char key = uart_getc_logical();
            uart_puts("\r\n游戏结束\r\n");
            if (key == 'R' || key == 'r') {
                restart_requested = 1;
                continue;
            }
        }
        uart_puts("发送 R 可重新开始游戏...\r\n");
        for (;;) {
            char key = uart_getc_logical();
            if (key == 'R' || key == 'r') {
                restart_requested = 1;
                break;
            }
        }
    }
}
