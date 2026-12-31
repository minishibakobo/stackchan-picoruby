#include "bench.h"

#include <esp_heap_caps.h>
#include <esp_memory_utils.h>
#include <freertos/FreeRTOS.h>
#include <freertos/task.h>
#include <string.h>

#if CONFIG_HEAP_USE_HOOKS
static volatile unsigned lowest = 0xffffffff, size_then;
static char task_then[16];

void
esp_heap_trace_alloc_hook(void *ptr, size_t size, uint32_t caps)
{
  if (!esp_ptr_internal(ptr)) return;
  unsigned left = heap_caps_get_free_size(INTERNAL);
  if (left >= lowest) return;
  lowest = left;
  size_then = size;
  strlcpy(task_then, xTaskGetSchedulerState() == taskSCHEDULER_NOT_STARTED ? "boot" : pcTaskGetName(NULL), sizeof(task_then));
}

void
esp_heap_trace_free_hook(void *ptr)
{
}
#endif

void
bench_say_low(void)
{
#if CONFIG_HEAP_USE_HOOKS
  say("{\"lowest\":%u,\"size\":%u,\"task\":\"%s\"}\n", lowest, size_then, task_then);
#else
  say("{}\n");
#endif
}
