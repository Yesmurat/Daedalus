/*
The console (console.h). A task's characters go into a queue, and IRQ_EN
is set; the UART-ready interrupt is then pending whenever the UART is idle,
and its handler sends one character per interrupt, clearing IRQ_EN once
the queue is empty. A task enabling it again after its own send can't race
the handler: the handler runs to completion first.

console_printf holds a mutex for the whole message, once the scheduler
runs; before that (main) only one thread prints anyway.
*/
#include <stdarg.h>
#include "FreeRTOS.h"
#include "queue.h"
#include "semphr.h"
#include "task.h"
#include "soc.h"
#include "console.h"

static QueueHandle_t     chars;
static SemaphoreHandle_t lock;

void console_init(void) {

	chars = xQueueCreate(256, 1);
	lock  = xSemaphoreCreateMutex();
	configASSERT(chars && lock);

}

static void put_queued(char c) {

	xQueueSend(chars, &c, portMAX_DELAY);
	IRQ_EN = 1;

}

static void put_polled(char c) {

	while (UART & UART_BUSY)
		;

	UART = (uint8_t)c;

}

void console_isr(void) {

	BaseType_t woken = pdFALSE;
	char c;

	if (xQueueReceiveFromISR(chars, &c, &woken)) {
		UART = (uint8_t)c;
	}

	else {
		IRQ_EN = 0;
	}

	portYIELD_FROM_ISR(woken);

}

// The formatter, for both kinds of output
static void format(void (*put)(char), const char *fmt, va_list ap) {

	for (; *fmt; fmt++) {

		if (*fmt != '%') {
			put(*fmt);
			continue;
		}

		fmt++;
		char pad = ' ';
		int width = 0;

		if (*fmt == '0') {
			pad = *fmt++;
		}

		while (*fmt >= '0' && *fmt <= '9')
			width = width * 10 + *fmt++ - '0';

		char buf[12], *p = buf + sizeof buf;
		const char *s = p;
		uint32_t u;
		int neg = 0;

		switch (*fmt) {

			case 'd': {

				int32_t v = va_arg(ap, int32_t);
				neg = v < 0;
				u = neg ? -(uint32_t)v : (uint32_t)v;

				do {
					*--p = (char)('0' + u % 10);
				} while (u /= 10);

				s = p;
				break;

			}

			case 'u': {

				u = va_arg(ap, uint32_t);

				do {
					*--p = (char)('0' + u % 10);
				} while (u /= 10);

				s = p;
				break;

			}

			case 'x': {

				u = va_arg(ap, uint32_t);

				do {
					*--p = "0123456789abcdef"[u & 15];
				} while (u >>= 4);

				s = p;
				break;

			}

			case 'c': {

				*--p = (char)va_arg(ap, int);
				s = p;
				break;

			}

			case 's': {

				s = va_arg(ap, const char *);
				p = (char *)s;

				while (*p)
					p++;

				break;

			}

			case '\0': {

				return;

			}

			default: {

				put(*fmt);
				continue;

			}

		}

		int len = (int)((*fmt == 's' ? p : buf + sizeof buf) - s) + neg;

		if (neg && pad == '0') {
			put('-');
		}

		for (; len < width; len++)
			put(pad);

		if (neg && pad != '0') {
			put('-');
		}

		if (*fmt == 's') {

			while (*s)
				put(*s++);

		}

		else {

			while (s < buf + sizeof buf)
				put(*s++);

		}

	}

}

void console_printf(const char *fmt, ...) {

	int locked = xTaskGetSchedulerState() == taskSCHEDULER_RUNNING;

	if (locked) {
		xSemaphoreTake(lock, portMAX_DELAY);
	}

	va_list ap;
	va_start(ap, fmt);
	format(put_queued, fmt, ap);
	va_end(ap);

	if (locked) {
		xSemaphoreGive(lock);
	}

}

void console_panic(const char *fmt, ...) {

	__asm volatile ("csrc mstatus, 8"); // MIE off
	IRQ_EN = 0;
	put_polled('\n');

	va_list ap;
	va_start(ap, fmt);
	format(put_polled, fmt, ap);
	va_end(ap);

	for (;;)
		;

}
