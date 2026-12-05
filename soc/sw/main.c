// Demo firmware: greets over the UART, then counts once a second in binary
// on LED1-5, toggling the green LED with each count.
#include "soc.h"

static void uart_putc(char c)
{
    while (UART & UART_BUSY)
        ;
    UART = (uint8_t)c;
}

static void uart_puts(const char *s)
{
    while (*s)
        uart_putc(*s++);
}

int main(void)
{
    uart_puts("Hello from Daedalus - RV32IM on an iCE40!\r\n");

    uint32_t second = CLK_HZ;
    uint32_t next   = TIMER + second;

    for (uint32_t count = 0;; count++) {
        LEDS = (count & 0x1f) | ((count & 1) ? LED_GREEN : 0);

        while ((int32_t)(TIMER - next) < 0)
            ;
        next += second;
    }
}
