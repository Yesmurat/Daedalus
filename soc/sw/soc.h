// Memory-mapped peripherals of soc/soc.sv.
#ifndef SOC_H
#define SOC_H

#include <stdint.h>

#define SOC_REG(offset) (*(volatile uint32_t *)(0x40000000u + (offset)))

#define LEDS   SOC_REG(0x0) // R/W: bits 4:0 = LED1-5, bit 5 = red, bit 6 = green
#define UART   SOC_REG(0x4) // W: send the low byte; R: bit 0 = busy
#define TIMER  SOC_REG(0x8) // R: clock cycles since reset
#define CLK_HZ SOC_REG(0xC) // R: clock frequency in Hz

#define UART_BUSY  1u
#define LED_RED    (1u << 5)
#define LED_GREEN  (1u << 6)

#endif
