/*
FreeRTOS demo and test on the SoC. Each test runs in its own tasks, checks
its own result and reports to the supervisor, which prints PASS once all
have passed (bench/sim_main.cpp stops on it). Anything wrong - a failed
check, an assertion, a trap, a stack overflow - prints a FAIL line.

	queue      a producer and a consumer through a 4-deep queue: both block
	timer      an auto-reload software timer gives a semaphore every 10 ticks
	mutex      two priorities take turns on a shared counter, holding a
	           mutex across a delay (priority inheritance)
	tick       xTaskDelayUntil for 50 ticks, against mtime's clock cycles
	slicing    two equal-priority tasks that never block both make progress:
	           preemption by the tick
The console itself tests the external interrupt (console.c).
*/
#include "FreeRTOS.h"
#include "queue.h"
#include "semphr.h"
#include "task.h"
#include "timers.h"
#include "soc.h"
#include "console.h"

#define TESTS      4 // reporting to the supervisor; slicing is checked by it
#define STACK      256

static SemaphoreHandle_t done; // a give per finished test
static volatile int failed;

static void report(const char *test, int ok, const char *detail, uint32_t value) {

	if (!ok) {
		failed = 1;
	}

	console_printf("  %s: %s (%s %u)\n", test, ok ? "ok" : "FAILED", detail, value);
	xSemaphoreGive(done);

}

static uint64_t mtime(void) {

	uint32_t hi, lo;

	do {
		hi = MTIMEH;
		lo = MTIME;
	} while (hi != MTIMEH);

	return ((uint64_t)hi << 32) | lo;

}

// ---------------------------------------------------------------
// queue
#define ITEMS 32
static QueueHandle_t items;

static void producer(void *arg) {

	(void)arg;

	for (uint32_t i = 1; i <= ITEMS; i++) {

		xQueueSend(items, &i, portMAX_DELAY);

		if (i % 8 == 0) {
			vTaskDelay(1); // let the consumer drain, and wait on an empty queue
		}

	}

	vTaskDelete(NULL);

}

static void consumer(void *arg) {

	(void)arg;
	uint32_t v, sum = 0, in_order = 1;

	for (uint32_t i = 1; i <= ITEMS; i++) {
		xQueueReceive(items, &v, portMAX_DELAY);
		in_order &= v == i;
		sum += v;
	}

	report("queue", in_order && sum == ITEMS * (ITEMS + 1) / 2, "sum", sum);
	vTaskDelete(NULL);

}

// ---------------------------------------------------------------
// timer
#define PERIOD 10
#define GIVES  5
static SemaphoreHandle_t tick_sem;

static void timer_cb(TimerHandle_t t) {

	(void)t;
	xSemaphoreGive(tick_sem);

}

static void timer_waiter(void *arg) {

	(void)arg;
	TimerHandle_t t = xTimerCreate("timer", PERIOD, pdTRUE, NULL, timer_cb);
	configASSERT(t);
	xTimerStart(t, portMAX_DELAY);

	TickType_t last = 0, worst = 0;

	for (int i = 0; i <= GIVES; i++) {

		xSemaphoreTake(tick_sem, portMAX_DELAY);
		TickType_t now = xTaskGetTickCount();
		TickType_t off = now - last > PERIOD ? now - last - PERIOD : PERIOD - (now - last);

		if (i > 0 && off > worst) {
			worst = off; // the first give is a period after the start
		}

		last = now;

	}

	xTimerStop(t, portMAX_DELAY);
	report("timer", worst == 0, "period error, ticks", worst);
	vTaskDelete(NULL);

}

// ---------------------------------------------------------------
// mutex
#define ROUNDS 10
static SemaphoreHandle_t mutex;
static volatile uint32_t shared, finished;

static void mutex_task(void *arg) {

	(void)arg;

	for (int i = 0; i < ROUNDS; i++) {
		xSemaphoreTake(mutex, portMAX_DELAY);
		uint32_t v = shared;
		vTaskDelay(1); // the other task blocks on the mutex meanwhile
		shared = v + 1;
		xSemaphoreGive(mutex);
		taskYIELD();
	}

	taskENTER_CRITICAL();
	int last = ++finished == 2;
	taskEXIT_CRITICAL();

	if (last) {
		report("mutex", shared == 2 * ROUNDS, "count", shared);
	}

	vTaskDelete(NULL);

}

// ---------------------------------------------------------------
// tick
#define DELAY 50

static void tick_task(void *arg) {

	(void)arg;
	TickType_t start = xTaskGetTickCount(), wake = start;
	uint64_t t0 = mtime();
	xTaskDelayUntil(&wake, DELAY);
	uint32_t ticks = xTaskGetTickCount() - start;
	uint32_t cycles = (uint32_t)(mtime() - t0);
	uint32_t per_tick = configCPU_CLOCK_HZ / configTICK_RATE_HZ;
	// a tick boundary on each side: between DELAY - 1 and DELAY + 1 ticks of cycles
	int ok = ticks == DELAY && cycles > (DELAY - 1) * per_tick && cycles < (DELAY + 1) * per_tick;
	report("tick", ok, "cycles", cycles);
	vTaskDelete(NULL);

}

// ---------------------------------------------------------------
// slicing: spinners that never block
static volatile uint32_t spins[2];

static void spinner(void *arg) {

	volatile uint32_t *n = arg;

	for (;;)
		(*n)++;

}

// ---------------------------------------------------------------
static void supervisor(void *arg) {

	(void)arg;
	TickType_t start = xTaskGetTickCount();

	for (int i = 0; i < TESTS; i++) {

		if (!xSemaphoreTake(done, pdMS_TO_TICKS(2000))) {
			console_panic("FAIL: %d of %d tests reported within 2 s\n", i, TESTS);
		}

	}

	uint32_t a = spins[0], b = spins[1];
	vTaskDelay(20);
	uint32_t da = spins[0] - a, db = spins[1] - b;
	int sliced = a && b && da && db;

	if (!sliced) {
		failed = 1;
	}

	console_printf("  slicing: %s (spins %u and %u over 20 ticks)\n", sliced ? "ok" : "FAILED", da, db);

	uint32_t ticks = xTaskGetTickCount() - start;
	console_printf("%s: FreeRTOS demo, %u ticks, %u bytes of heap left\n",
		failed ? "FAIL" : "PASS", ticks, (uint32_t)xPortGetMinimumEverFreeHeapSize());
	vTaskSuspend(NULL);

}

static void create(TaskFunction_t f, const char *name, UBaseType_t prio, void *arg) {

	BaseType_t ok = xTaskCreate(f, name, STACK, arg, prio, NULL);
	configASSERT(ok == pdPASS);

}

int main(void) {

	console_init();
	console_printf("FreeRTOS %s on the Daedalus SoC, %u Hz, tick %u Hz\n",
		tskKERNEL_VERSION_NUMBER, (uint32_t)configCPU_CLOCK_HZ, (uint32_t)configTICK_RATE_HZ);

	if (CLK_HZ != configCPU_CLOCK_HZ) {
		console_panic("FAIL: the SoC runs at %u Hz, the kernel was built for %u\n", CLK_HZ, (uint32_t)configCPU_CLOCK_HZ);
	}

	done     = xSemaphoreCreateCounting(TESTS, 0);
	items    = xQueueCreate(4, sizeof(uint32_t));
	tick_sem = xSemaphoreCreateBinary();
	mutex    = xSemaphoreCreateMutex();
	configASSERT(done && items && tick_sem && mutex);

	create(supervisor,   "super",    3, NULL);
	create(producer,     "producer", 2, NULL);
	create(consumer,     "consumer", 2, NULL);
	create(timer_waiter, "timer",    4, NULL); // the timer task's: woken the moment it gives
	create(mutex_task,   "mutex hi", 2, NULL);
	create(mutex_task,   "mutex lo", 1, NULL);
	create(tick_task,    "tick",     3, NULL);
	create(spinner,      "spin a",   1, (void *)&spins[0]);
	create(spinner,      "spin b",   1, (void *)&spins[1]);

	vTaskStartScheduler();
	console_panic("FAIL: the scheduler returned\n");

}

// ---------------------------------------------------------------
// The kernel's hooks, and traps it doesn't handle itself
void rtos_assert_failed(const char *file, int line) {

	console_panic("FAIL: assertion at %s:%d\n", file, line);

}

void vApplicationMallocFailedHook(void) {

	console_panic("FAIL: out of heap\n");

}

void vApplicationStackOverflowHook(TaskHandle_t task, char *name) {

	(void)task;
	console_panic("FAIL: stack overflow in %s\n", name);

}

// mcause's top bit marks an interrupt: 11 is the external one
#define CAUSE_EXTERNAL ((UBaseType_t)1 << (__riscv_xlen - 1) | 11)

void freertos_risc_v_application_interrupt_handler(UBaseType_t mcause) {

	if (mcause == CAUSE_EXTERNAL) {
		console_isr(); // external: the UART is ready
	}

	else {
		console_panic("FAIL: unexpected interrupt, mcause %x\n", (uint32_t)mcause);
	}

}

void freertos_risc_v_application_exception_handler(UBaseType_t mcause) {

	UBaseType_t mepc, mtval;
	__asm volatile ("csrr %0, mepc" : "=r"(mepc));
	__asm volatile ("csrr %0, mtval" : "=r"(mtval));
	console_panic("FAIL: exception, mcause %x, mepc %x, mtval %x\n",
		(uint32_t)mcause, (uint32_t)mepc, (uint32_t)mtval);

}
