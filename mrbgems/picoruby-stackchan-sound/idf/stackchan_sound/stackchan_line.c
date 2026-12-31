#include <stdio.h>
#include <string.h>

#include "freertos/FreeRTOS.h"
#include "freertos/semphr.h"
#include "freertos/task.h"
#include "driver/i2s_std.h"
#include "esp_heap_caps.h"
#include "esp_timer.h"

#include "../../engine/overlay/src/stackchan_voice_port.h"
#include "../../include/stackchan_dma_clock.h"
#include "../../include/stackchan_duplex.h"
#include "../../include/stackchan_ear.h"
#include "../../include/stackchan_ear_port.h"
#include "../../include/stackchan_line.h"
#include "../../include/stackchan_tasks.h"

#define BCLK_PIN        GPIO_NUM_34
#define WS_PIN          GPIO_NUM_33
#define SPEAKER_PIN     GPIO_NUM_13
#define MICROPHONE_PIN  GPIO_NUM_14
#define BLOCK_US        5000
#define PIECE           128
#define FULL_WAIT_MS    10
#define VM_PRIORITY     2

static stackchan_duplex_t duplex;
static stackchan_dma_clock_t sent_clock, received_clock;
static i2s_chan_handle_t speaker, microphone;
static SemaphoreHandle_t opened;
static int16_t *line_mic, *line_reference;
static int mclk, isr_core = -1;
static bool is_open, with_microphone;

static bool
on_sent(i2s_chan_handle_t handle, i2s_event_data_t *event, void *context)
{
  (void)handle;
  (void)context;
  isr_core = xPortGetCoreID();
  stackchan_duplex_on_sent(&duplex, event->dma_buf,
                           stackchan_dma_clock_elapsed(&sent_clock, event->dma_buf, esp_timer_get_time(), BLOCK_US));
  return false;
}

static bool
on_received(i2s_chan_handle_t handle, i2s_event_data_t *event, void *context)
{
  (void)handle;
  (void)context;
  stackchan_duplex_on_recv(&duplex, event->dma_buf,
                           stackchan_dma_clock_elapsed(&received_clock, event->dma_buf, esp_timer_get_time(), BLOCK_US));
  return stackchan_duplex_ready(&duplex) >= STACKCHAN_EAR_LINE_FRAMES && stackchan_tasks_wake_ear_from_isr();
}

static bool
open_i2s(void)
{
  const i2s_chan_config_t channel = I2S_CHANNEL_DEFAULT_CONFIG(I2S_NUM_1, I2S_ROLE_MASTER);
  const i2s_std_config_t config = {
    .clk_cfg = I2S_STD_CLK_DEFAULT_CONFIG(STACKCHAN_DUPLEX_RATE),
    .slot_cfg = I2S_STD_PHILIPS_SLOT_DEFAULT_CONFIG(I2S_DATA_BIT_WIDTH_16BIT, I2S_SLOT_MODE_STEREO),
    .gpio_cfg = { .mclk = mclk, .bclk = BCLK_PIN, .ws = WS_PIN, .dout = SPEAKER_PIN, .din = MICROPHONE_PIN },
  };
  const i2s_event_callbacks_t when_sent = { .on_sent = on_sent };
  const i2s_event_callbacks_t when_received = { .on_recv = on_received };
  if (i2s_new_channel(&channel, &speaker, with_microphone ? &microphone : NULL) != ESP_OK) return false;
  if (!with_microphone) {
    return i2s_channel_init_std_mode(speaker, &config) == ESP_OK
        && i2s_channel_register_event_callback(speaker, &when_sent, NULL) == ESP_OK
        && i2s_channel_enable(speaker) == ESP_OK;
  }
  return i2s_channel_init_std_mode(speaker, &config) == ESP_OK
      && i2s_channel_init_std_mode(microphone, &config) == ESP_OK
      && i2s_channel_register_event_callback(speaker, &when_sent, NULL) == ESP_OK
      && i2s_channel_register_event_callback(microphone, &when_received, NULL) == ESP_OK
      && i2s_channel_enable(microphone) == ESP_OK
      && i2s_channel_enable(speaker) == ESP_OK;
}

static void
open_line(void)
{
  is_open = open_i2s();
  xSemaphoreGive(opened);
}

static bool
hear(void)
{
  while (stackchan_duplex_read(&duplex, line_mic, line_reference, STACKCHAN_EAR_LINE_FRAMES))
    stackchan_ear_chunk(line_mic, line_reference);
  return true;
}

bool
stackchan_line_open(int mclk_pin, bool hears)
{
  if (uxTaskPriorityGet(NULL) < VM_PRIORITY) vTaskPrioritySet(NULL, VM_PRIORITY);
  if (is_open) return hears == with_microphone && (!hears || stackchan_tasks_start_ear(hear));
  if (opened != NULL) return false;
  const uint32_t psram = MALLOC_CAP_SPIRAM | MALLOC_CAP_8BIT;
  int16_t *rings = heap_caps_calloc(3, STACKCHAN_DUPLEX_RING_BYTES, psram);
  line_mic = heap_caps_malloc(STACKCHAN_EAR_LINE_FRAMES * sizeof *line_mic, psram);
  line_reference = heap_caps_malloc(STACKCHAN_EAR_LINE_FRAMES * sizeof *line_reference, psram);
  opened = xSemaphoreCreateBinary();
  if (!rings || !line_mic || !line_reference || !opened) return false;
  mclk = mclk_pin;
  with_microphone = hears;
  stackchan_duplex_init(&duplex, rings, rings + STACKCHAN_DUPLEX_RING_SAMPLES, rings + 2 * STACKCHAN_DUPLEX_RING_SAMPLES, 0);
  if (!stackchan_voice_port_run(open_line)) return false;
  xSemaphoreTake(opened, portMAX_DELAY);
  return is_open && (!hears || stackchan_tasks_start_ear(hear));
}

static stackchan_resampler_t up;
static int up_rate;
static bool cut;

bool
stackchan_voice_port_write(const int16_t *samples, int count, int rate)
{
  int16_t louder[PIECE * 6];
  if (!is_open) return false;
  if (rate != up_rate) {
    stackchan_resample_init(&up, rate == 8000 ? STACKCHAN_RESAMPLE_8K_TO_48K : STACKCHAN_RESAMPLE_24K_TO_48K);
    up_rate = rate;
  }
  while (count > 0) {
    const int piece = count < PIECE ? count : PIECE;
    const size_t made = stackchan_resample(&up, samples, piece, louder);
    size_t kept = 0;
    while (kept < made) {
      if (__atomic_load_n(&cut, __ATOMIC_ACQUIRE)) return false;
      kept += stackchan_duplex_write(&duplex, louder + kept, made - kept);
      if (kept < made) vTaskDelay(pdMS_TO_TICKS(FULL_WAIT_MS));
    }
    samples += piece;
    count -= piece;
  }
  return true;
}

void
stackchan_voice_port_finish(void)
{
  if (!is_open) return;
  stackchan_duplex_end(&duplex);
  while (!stackchan_duplex_drained(&duplex)) vTaskDelay(pdMS_TO_TICKS(FULL_WAIT_MS));
  up_rate = 0;
  __atomic_store_n(&cut, false, __ATOMIC_RELEASE);
}

bool
stackchan_voice_port_was_cut(void)
{
  return __atomic_load_n(&cut, __ATOMIC_ACQUIRE);
}

int
stackchan_voice_port_level(void)
{
  return stackchan_duplex_level(&duplex);
}

void *
stackchan_ear_port_alloc(size_t bytes, bool internal)
{
  return heap_caps_aligned_calloc(16, 1, bytes, (internal ? MALLOC_CAP_INTERNAL : MALLOC_CAP_SPIRAM) | MALLOC_CAP_8BIT);
}

bool
stackchan_ear_port_sounding(void)
{
  return is_open && !stackchan_duplex_drained(&duplex);
}

int
stackchan_ear_port_waited_ms(void)
{
  return ((int)stackchan_duplex_ready(&duplex) + STACKCHAN_EAR_LINE_FRAMES) / (STACKCHAN_DUPLEX_RATE / 1000);
}

void
stackchan_ear_port_rank(int rank)
{
  const UBaseType_t priority = VM_PRIORITY - 1 + rank;
  if (uxTaskPriorityGet(NULL) != priority) vTaskPrioritySet(NULL, priority);
}

void
stackchan_ear_port_duck(int on)
{
  stackchan_duplex_set_gain(&duplex, on ? STACKCHAN_DUPLEX_GAIN_DUCKED : STACKCHAN_DUPLEX_GAIN_UNITY);
}

void
stackchan_ear_port_cut(void)
{
  __atomic_store_n(&cut, true, __ATOMIC_RELEASE);
  stackchan_duplex_flush(&duplex);
}

void
stackchan_ear_port_sleep_ms(int ms)
{
  vTaskDelay(pdMS_TO_TICKS(ms) + 1);
}

int64_t
stackchan_ear_port_now_us(void)
{
  return esp_timer_get_time();
}

void
stackchan_ear_port_line(char *out, size_t room)
{
  stackchan_duplex_counts_t counts;
  stackchan_duplex_counts(&duplex, &counts);
  snprintf(out, room, "isr_core:%d,skip:%d,resync:%d,starved:%d,ear_drop:%d,ear_stack:%d,internal_least:%d", isr_core,
           (int)counts.skip, (int)counts.resync, (int)counts.starved, (int)counts.ear_drop,
           stackchan_tasks_ear_stack_free(),
           (int)heap_caps_get_minimum_free_size(MALLOC_CAP_INTERNAL | MALLOC_CAP_8BIT));
}
