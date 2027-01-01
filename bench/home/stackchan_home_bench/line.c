#include <freertos/FreeRTOS.h>

#include <driver/i2s_common.h>
#include <esp_attr.h>
#include <esp_freertos_hooks.h>
#include <stackchan_ear.h>
#include <string.h>

#define BLOCKS   6
#define SAMPLES  480
#define BLOCK_MS 5

typedef struct {
  i2s_chan_handle_t handle;
  i2s_isr_callback_t done;
  void *context;
} line_t;

static EXT_RAM_BSS_ATTR int16_t out[BLOCKS][SAMPLES], in[BLOCKS][SAMPLES];
static line_t speaker, microphone;
static volatile bool runs;
static int at;

static void
finish(line_t *line, int16_t *block)
{
  i2s_event_data_t event = { .dma_buf = block, .size = sizeof(out[0]) };
  if (line->done && line->done(line->handle, &event, line->context)) portYIELD_FROM_ISR();
}

static void
one_block(void)
{
  memcpy(in[at], out[at], sizeof(in[at]));
  finish(&speaker, out[at]);
  finish(&microphone, in[at]);
  at = (at + 1) % BLOCKS;
}

static void
on_tick(void)
{
  static int passed_ms;
  if (!runs) return;
  for (passed_ms += portTICK_PERIOD_MS; passed_ms >= BLOCK_MS; passed_ms -= BLOCK_MS) one_block();
}

esp_err_t __real_i2s_channel_register_event_callback(i2s_chan_handle_t handle, const i2s_event_callbacks_t *callbacks, void *context);

esp_err_t
__wrap_i2s_channel_register_event_callback(i2s_chan_handle_t handle, const i2s_event_callbacks_t *callbacks, void *context)
{
  const esp_err_t err = __real_i2s_channel_register_event_callback(handle, callbacks, context);
  if (callbacks->on_sent) speaker = (line_t){ handle, callbacks->on_sent, context };
  if (callbacks->on_recv) microphone = (line_t){ handle, callbacks->on_recv, context };
  if (!speaker.done || !microphone.done || runs) return err;
  runs = true;
  return err == ESP_OK ? esp_register_freertos_tick_hook_for_cpu(on_tick, 0) : err;
}

void
__wrap_aec_process(const void *canceller, int16_t *mic, int16_t *reference, int16_t *cleaned)
{
  memcpy(cleaned, mic, STACKCHAN_EAR_FRAMES * sizeof(*cleaned));
}
