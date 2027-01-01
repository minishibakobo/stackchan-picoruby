#include "bench.h"

#include <esp_timer.h>
#include <freertos/FreeRTOS.h>
#include <freertos/task.h>
#include <muse_chat.h>
#include <stackchan_call.h>
#include <stackchan_call_port.h>
#include <stackchan_ear.h>

#define REPLY_US 3000000
#define TURN_US  6000000

static volatile bool ready, told, ending;
static volatile unsigned sent, read_samples;
static int64_t began_at;

bool
__wrap_stackchan_call_port_ready(void)
{
  return ready;
}

void
__wrap_stackchan_call_port_begin(void)
{
  told = ending = false;
  sent = read_samples = 0;
  began_at = esp_timer_get_time();
}

void
__wrap_stackchan_call_port_end(void)
{
  ending = true;
}

stackchan_call_event_t
__wrap_stackchan_call_port_event(void)
{
  if (ending) return STACKCHAN_CALL_ENDED;
  if (told) return STACKCHAN_CALL_NOTHING;
  told = true;
  return STACKCHAN_CALL_LIVE;
}

size_t
__wrap_stackchan_call_port_read(int16_t *samples, size_t room, bool *flushed)
{
  const int64_t since = esp_timer_get_time() - began_at;
  if (since % TURN_US >= REPLY_US) return 0;
  for (size_t i = 0; i < room; i++) samples[i] = i % 32 < 16 ? 3000 : -3000;
  read_samples += room;
  return room;
}

void
__wrap_stackchan_call_port_send(const int16_t *samples, size_t count)
{
  sent += count;
}

void
bench_call(bool wanted)
{
  ready = wanted;
  for (int i = 0; i < 100 && stackchan_call_is_on() != wanted; i++) vTaskDelay(pdMS_TO_TICKS(100));
  say("{\"on\":%s}\n", stackchan_call_is_on() ? "true" : "false");
}

void
bench_say_call(void)
{
  say("{\"on\":%s,\"sent\":%u,\"read\":%u,\"chat_task\":%s,\"ear\":\"", stackchan_call_is_on() ? "true" : "false", sent, read_samples,
      xTaskGetHandle("muse_chat") ? "true" : "false");
  say("%s\"}\n", stackchan_ear_report());
}
