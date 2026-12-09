# The simulated SoC's configuration, shared by bench/Makefile and
# rtos/Makefile. CLK_HZ is only the simulated clock: it turns the timer's
# cycles into seconds and sets the UART's bit time (and FreeRTOS's tick);
# CoreMark's score per MHz doesn't depend on it. DMEM is 64 KB, for
# FreeRTOS's heap; CoreMark links for 16 KB of it (link.ld), and as the
# memories decode only low address bits, its addresses are unchanged.
CLK_HZ     := 16875000
BAUD       := 115200
IMEM_DEPTH := 8192
DMEM_DEPTH := 16384
