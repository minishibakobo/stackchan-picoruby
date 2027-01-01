#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "../../mrbgems/picoruby-stackchan-home/include/stackchan_call.h"
#include "../../mrbgems/picoruby-stackchan-home/include/stackchan_call_port.h"
#include "../../mrbgems/picoruby-stackchan-sound/engine/overlay/src/stackchan_voice_port.h"
#include "../../mrbgems/picoruby-stackchan-sound/include/stackchan_ear.h"
#include "../../mrbgems/picoruby-stackchan-sound/include/stackchan_ear_port.h"

#define CHUNK_US 32000
#define NEVER    1000000

static int live_ms, reply_ms, reply_until_ms, peak, flush_ms, end_ms, hang_up_ms;
static int64_t now_us, heard_at;
static int replied, live_told, flushed_once, ended_told;
static stackchan_ear_listener_t listener;
static void (*job)(void);

static int now_ms(void) { return (int)(now_us / 1000); }

static void
pass(int64_t us)
{
  static const int16_t chunk[STACKCHAN_EAR_FRAMES];
  now_us += us;
  for (; heard_at + CHUNK_US <= now_us; heard_at += CHUNK_US) {
    if (listener) listener(chunk, STACKCHAN_EAR_FRAMES);
  }
  if (now_ms() >= hang_up_ms) stackchan_call_hang_up();
}

int64_t stackchan_ear_port_now_us(void) { return now_us; }
void stackchan_ear_port_sleep_ms(int ms) { pass(ms * 1000); }
void stackchan_ear_port_cut(void) { printf("cut %d\n", now_ms()); }
void stackchan_ear_send_to(stackchan_ear_listener_t to) { listener = to; }
void stackchan_voice_port_finish(void) { printf("finish %d\n", now_ms()); }
bool stackchan_voice_port_run(void (*run)(void)) { job = run; return true; }

bool
stackchan_voice_port_write(const int16_t *samples, int count, int rate)
{
  (void)samples;
  printf("play %d\n", now_ms());
  pass((int64_t)count * 1000000 / rate);
  return true;
}

bool stackchan_call_port_ready(void) { return true; }
void stackchan_call_port_begin(void) { printf("begin %d\n", now_ms()); }
void stackchan_call_port_send(const int16_t *samples, size_t count) { (void)samples; (void)count; printf("send %d\n", now_ms()); }

void
stackchan_call_port_end(void)
{
  printf("end %d\n", now_ms());
  if (end_ms < NEVER) end_ms = now_ms() + 100;
}

stackchan_call_event_t
stackchan_call_port_event(void)
{
  if (!live_told && now_ms() >= live_ms) return live_told = 1, STACKCHAN_CALL_LIVE;
  if (!ended_told && now_ms() >= end_ms) return ended_told = 1, STACKCHAN_CALL_ENDED;
  return STACKCHAN_CALL_NOTHING;
}

size_t
stackchan_call_port_read(int16_t *samples, size_t room, bool *flushed)
{
  if (!flushed_once && now_ms() >= flush_ms) {
    *flushed = true;
    flushed_once = 1;
    replied = reply_until_ms;
    return 0;
  }
  if (now_ms() < reply_ms || reply_ms + replied >= reply_until_ms) return 0;
  for (size_t i = 0; i < room; i++) samples[i] = (int16_t)(i % 2 ? peak : -peak);
  replied += (int)(room / 16);
  return room;
}

int
main(int argc, char **argv)
{
  if (argc != 8) return 2;
  live_ms = atoi(argv[1]);
  reply_ms = atoi(argv[2]);
  reply_until_ms = atoi(argv[3]);
  peak = atoi(argv[4]);
  flush_ms = atoi(argv[5]);
  end_ms = atoi(argv[6]);
  hang_up_ms = atoi(argv[7]);
  if (!stackchan_call_start() || stackchan_call_start() || !stackchan_call_is_on()) return 3;
  job();
  if (stackchan_call_is_on() || listener) return 4;
  printf("over %d\n", now_ms());
  return 0;
}
