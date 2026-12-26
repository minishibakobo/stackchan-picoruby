#include "freertos/FreeRTOS.h"
#include "freertos/task.h"
#include "freertos/idf_additions.h"
#include "esp_heap_caps.h"
#include "esp_timer.h"

#include "../../engine/overlay/src/stackchan_voice_port.h"

#define VOICE_CORE        1
#define VOICE_STACK_BYTES 16384

int I2S_write(const uint8_t *pcm, uint32_t nbytes);

static TaskHandle_t task = NULL;
static void (*volatile next_job)(void) = NULL;

static void
voice_main(void *arg)
{
  (void)arg;
  for (;;) {
    ulTaskNotifyTake(pdTRUE, portMAX_DELAY);
    next_job();
  }
}

void *
stackchan_voice_port_alloc(size_t bytes)
{
  return heap_caps_calloc(1, bytes, MALLOC_CAP_SPIRAM | MALLOC_CAP_8BIT);
}

bool
stackchan_voice_port_run(void (*job)(void))
{
  if (task == NULL &&
      xTaskCreatePinnedToCoreWithCaps(voice_main, "voice", VOICE_STACK_BYTES, NULL, tskIDLE_PRIORITY + 1, &task,
                                      VOICE_CORE, MALLOC_CAP_SPIRAM | MALLOC_CAP_8BIT) != pdPASS) {
    task = NULL;
    return false;
  }
  next_job = job;
  xTaskNotifyGive(task);
  return true;
}

bool
stackchan_voice_port_write(const int16_t *samples, int count)
{
  return I2S_write((const uint8_t *)samples, (uint32_t)count * 2) == count * 4;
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
