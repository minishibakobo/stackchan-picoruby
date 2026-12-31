#include "heap_report.h"
#include <driver/uart.h>
#include <esp_heap_caps.h>
#include <freertos/FreeRTOS.h>
#include <freertos/task.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

#define EVERY_MS 200
#define STACKS_EVERY 10

#define REPORT_UART UART_NUM_1

static void report(const char *format, ...)
{
    char line[96];
    va_list args;
    va_start(args, format);
    int size = vsnprintf(line, sizeof(line), format, args);
    va_end(args);
#ifdef CONFIG_ESP_CONSOLE_USB_SERIAL_JTAG
    write(STDOUT_FILENO, line, size);
#else
    uart_write_bytes(REPORT_UART, line, size);
#endif
}

static void print_stacks(void)
{
    UBaseType_t count = uxTaskGetNumberOfTasks() + 4;
    TaskStatus_t *tasks = calloc(count, sizeof(TaskStatus_t));
    if (!tasks) {
        return;
    }
    count = uxTaskGetSystemState(tasks, count, NULL);
    for (UBaseType_t i = 0; i < count; i++) {
        report("[STACK] %s=%u\n", tasks[i].pcTaskName, (unsigned)tasks[i].usStackHighWaterMark);
    }
    free(tasks);
}

static void heap_report(void *arg)
{
    const uint32_t internal = MALLOC_CAP_INTERNAL | MALLOC_CAP_8BIT;
    size_t was = 0;
    for (unsigned round = 1;; round++) {
        size_t least = heap_caps_get_minimum_free_size(internal);
        size_t now = heap_caps_get_free_size(internal);
        if (least != was || round % STACKS_EVERY == 0) {
            report("[HEAP] free=%u least=%u largest=%u\n", (unsigned)now, (unsigned)least,
                   (unsigned)heap_caps_get_largest_free_block(internal));
        }
        if (round % (STACKS_EVERY * 5) == 0) {
            print_stacks();
        }
        was = least;
        vTaskDelay(pdMS_TO_TICKS(EVERY_MS));
    }
}

void heap_report_start(void)
{
#ifndef CONFIG_ESP_CONSOLE_USB_SERIAL_JTAG
    ESP_ERROR_CHECK(uart_driver_install(REPORT_UART, 256, 0, 0, NULL, 0));
#endif
    xTaskCreate(heap_report, "heap_report", 3072, NULL, tskIDLE_PRIORITY + 1, NULL);
}
