/*
FreeRTOS configuration for the SoC (soc/soc.sv's memory map), with the
kernel's generic RISC-V port (machine timer, no chip extensions).

	clock      SOC_CLK_HZ, from the Makefile (bench/Makefile's CLK_HZ);
	           mtime counts clock cycles, so one tick is CLK_HZ / 1000 of them
	ISR stack  main()'s stack, reused once the scheduler runs (link.ld)
	heap       heap_4, in RAM
*/
#ifndef FREERTOS_CONFIG_H
#define FREERTOS_CONFIG_H

#ifndef SOC_CLK_HZ
#error "build with -DSOC_CLK_HZ=<clock in Hz> (see the Makefile)"
#endif

#define configCPU_CLOCK_HZ              SOC_CLK_HZ
#ifndef SOC_TICK_HZ
#define SOC_TICK_HZ                     1000 // the chip's build raises it (Makefile)
#endif
#define configTICK_RATE_HZ              SOC_TICK_HZ
#define configMTIME_BASE_ADDRESS        0x40010000
#define configMTIMECMP_BASE_ADDRESS     0x40010008

#define configUSE_PREEMPTION            1
#define configUSE_TIME_SLICING          1
#define configUSE_PORT_OPTIMISED_TASK_SELECTION 0
#define configTICK_TYPE_WIDTH_IN_BITS   TICK_TYPE_WIDTH_32_BITS
#define configMAX_PRIORITIES            5
#define configMINIMAL_STACK_SIZE        160 // words
#define configMAX_TASK_NAME_LEN         12
#define configIDLE_SHOULD_YIELD         1

#define configSUPPORT_DYNAMIC_ALLOCATION 1
#define configSUPPORT_STATIC_ALLOCATION 0
#if __riscv_xlen == 64
#define configTOTAL_HEAP_SIZE           (48 * 1024) // stacks of 8-byte words
#else
#define configTOTAL_HEAP_SIZE           (24 * 1024)
#endif

#define configUSE_MUTEXES               1
#define configUSE_RECURSIVE_MUTEXES     0
#define configUSE_COUNTING_SEMAPHORES   1
#define configUSE_TASK_NOTIFICATIONS    1
#define configQUEUE_REGISTRY_SIZE       0

#define configUSE_TIMERS                1
#define configTIMER_TASK_PRIORITY       (configMAX_PRIORITIES - 1)
#define configTIMER_QUEUE_LENGTH        8
#define configTIMER_TASK_STACK_DEPTH    (configMINIMAL_STACK_SIZE * 2)

#define configUSE_IDLE_HOOK             0
#define configUSE_TICK_HOOK             0
#define configUSE_MALLOC_FAILED_HOOK    1
#define configCHECK_FOR_STACK_OVERFLOW  2
#define configUSE_TRACE_FACILITY        0
#define configGENERATE_RUN_TIME_STATS   0
#define configUSE_CO_ROUTINES           0

#define INCLUDE_vTaskDelay              1
#define INCLUDE_vTaskDelete             1
#define INCLUDE_xTaskDelayUntil         1
#define INCLUDE_vTaskSuspend            1
#define INCLUDE_uxTaskGetStackHighWaterMark 1
#define INCLUDE_xTaskGetSchedulerState  1

// A failed assertion stops the demo with a FAIL line (main.c)
void rtos_assert_failed(const char *file, int line);
#define configASSERT(x) do { if (!(x)) rtos_assert_failed(__FILE__, __LINE__); } while (0)

#endif
