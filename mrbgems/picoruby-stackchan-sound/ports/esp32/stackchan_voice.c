#include "freertos/FreeRTOS.h"
#include "freertos/task.h"
#include "esp_heap_caps.h"
#include "esp_timer.h"

#include "../../engine/overlay/src/stackchan_voice_port.h"

void *
stackchan_voice_port_alloc(size_t bytes)
{
  return heap_caps_calloc(1, bytes, MALLOC_CAP_SPIRAM | MALLOC_CAP_8BIT);
}

int64_t
stackchan_voice_port_now_us(void)
{
  return esp_timer_get_time();
}

void
stackchan_voice_port_memory(int *stack_free, int *internal_free, int *internal_least)
{
  *stack_free = (int)uxTaskGetStackHighWaterMark(NULL);
  *internal_free = (int)heap_caps_get_free_size(MALLOC_CAP_INTERNAL | MALLOC_CAP_8BIT);
  *internal_least = (int)heap_caps_get_minimum_free_size(MALLOC_CAP_INTERNAL | MALLOC_CAP_8BIT);
}
