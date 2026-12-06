// Memory-mapped peripherals of soc/soc.sv.
#ifndef SOC_H
#define SOC_H

#include <stdint.h>

#define SOC_REG(offset) (*(volatile uint32_t *)(0x40000000u + (offset)))

#define LEDS   SOC_REG(0x0) // R/W: bits 4:0 = LED1-5, bit 5 = red, bit 6 = green
#define UART   SOC_REG(0x4) // W: send the low byte; R: bit 0 = busy
#define TIMER  SOC_REG(0x8) // R: clock cycles since reset
#define CLK_HZ SOC_REG(0xC) // R: clock frequency in Hz

#define MTIME     SOC_REG(0x10000) // R/W: machine timer, clock cycles (low word)
#define MTIMEH    SOC_REG(0x10004) //   high word
#define MTIMECMP  SOC_REG(0x10008) // R/W: timer interrupt when mtime >= mtimecmp
#define MTIMECMPH SOC_REG(0x1000C)
#define MSIP      SOC_REG(0x20000) // R/W: bit 0 = software interrupt
#define IRQ_EN    SOC_REG(0x20004) // R/W: bit 0 = external interrupt when the UART is ready

#define UART_BUSY  1u
#define LED_RED    (1u << 5)
#define LED_GREEN  (1u << 6)

#endif
