# The simulated SoC's configuration, shared by bench/Makefile and
# rtos/Makefile. CLK_HZ is only the simulated clock: it turns the timer's
# cycles into seconds and sets the UART's bit time (and FreeRTOS's tick);
# CoreMark's score per MHz doesn't depend on it. One RAM of 128 KB words:
# room for Embench's largest program (cubic, 54 KB of code: its
# double-precision math in software) and FreeRTOS's heap.
CLK_HZ    := 16875000
BAUD      := 115200
MEM_DEPTH := 32768
