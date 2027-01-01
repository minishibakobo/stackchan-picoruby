#include "stackchan_voice.h"

#include <stdint.h>
#include <stdio.h>
#include <string.h>

#include "mio-hyo.h"
#include "speak.h"
#include "stackchan_voice_port.h"
#include "yomi.h"

#define TEXT_BYTES  1024
#define BLOCK       128
#define REST_BLOCKS 10

extern const uint8_t yomi_dictionary[];
extern const uint32_t yomi_dictionary_bytes;

typedef struct {
  uint32_t voice[HYO_SPEAK_WORDS], reading[YOMI_WORDS];
  char text[TEXT_BYTES];
  yomi_dic dictionary;
} desk_t;

static desk_t *desk;
static int state = STACKCHAN_VOICE_IDLE, loudness;
static char problem[48];

static struct {
  int64_t started, queued_until, in_write, reading;
  int first_ms, spent_ms, samples, late, stack_free, internal_free, internal_least;
} timing;

static void
become(int now)
{
  __atomic_store_n(&state, now, __ATOMIC_RELEASE);
}

static int
fail(const char *why)
{
  if (stackchan_voice_port_was_cut()) return STACKCHAN_VOICE_CUT;
  snprintf(problem, sizeof problem, "%s", why);
  return STACKCHAN_VOICE_FAILED;
}

static bool
speak(int16_t *samples, int count)
{
  for (int i = 0; i < count; i++) {
    const int louder = samples[i] * loudness / 1000;
    samples[i] = (int16_t)(louder > INT16_MAX ? INT16_MAX : louder < INT16_MIN ? INT16_MIN : louder);
  }
  const int64_t before = stackchan_voice_port_now_us();
  if (!timing.samples) timing.first_ms = (int)((before - timing.started) / 1000);
  if (timing.queued_until && before > timing.queued_until) timing.late++;
  if (!stackchan_voice_port_write(samples, count, HYO_SPEAK_RATE)) return false;
  timing.in_write += stackchan_voice_port_now_us() - before;
  timing.queued_until = (timing.queued_until > before ? timing.queued_until : before) + (int64_t)count * 1000000 / HYO_SPEAK_RATE;
  timing.samples += count;
  return true;
}

static bool
play(void)
{
  int16_t samples[BLOCK];
  for (int count; (count = hyo_speak_read(desk->voice, samples, BLOCK)) > 0;)
    if (!speak(samples, count)) return false;
  return true;
}

static bool
rest(void)
{
  static const int16_t silence[BLOCK];
  const int64_t before = stackchan_voice_port_now_us();
  timing.queued_until = 0;
  for (int i = 0; i < REST_BLOCKS; i++)
    if (!stackchan_voice_port_write(silence, BLOCK, HYO_SPEAK_RATE)) return false;
  timing.in_write += stackchan_voice_port_now_us() - before;
  return true;
}

static const char *
next_reading(const char **text)
{
  const int64_t before = stackchan_voice_port_now_us();
  const char *reading = yomi_next(&desk->dictionary, desk->reading, text);
  timing.reading += stackchan_voice_port_now_us() - before;
  return reading;
}

static int
say(void)
{
  const char *text = desk->text;
  for (const char *reading; (reading = next_reading(&text));) {
    const int made = (int)hyo_speak_say(desk->voice, reading);
    if (made < 0) snprintf(problem, sizeof problem, "reading %d", made);
    if (made > 0 && (!play() || !rest())) return fail("i2s");
  }
  return STACKCHAN_VOICE_DONE;
}

static void
job(void)
{
  memset(&timing, 0, sizeof timing);
  problem[0] = 0;
  timing.started = stackchan_voice_port_now_us();
  const int result = say();
  stackchan_voice_port_finish();
  timing.spent_ms = (int)((stackchan_voice_port_now_us() - timing.started - timing.in_write) / 1000);
  stackchan_voice_port_memory(&timing.stack_free, &timing.internal_free, &timing.internal_least);
  become(result);
}

static bool
open_desk(void)
{
  static desk_t *made;
  if (desk) return true;
  if (!made) made = stackchan_voice_port_alloc(sizeof *made);
  if (!made || yomi_open(&made->dictionary, yomi_dictionary, yomi_dictionary_bytes) != 0) return false;
  if (hyo_speak_open(made->voice, hyo_voice_data, sizeof hyo_voice_data) != 0) return false;
  desk = made;
  return true;
}

bool
stackchan_voice_start(const char *text, int permille)
{
  if (stackchan_voice_state() == STACKCHAN_VOICE_WORKING || strlen(text) >= TEXT_BYTES) return false;
  if (!open_desk()) {
    become(fail("memory"));
    return false;
  }
  strcpy(desk->text, text);
  loudness = permille;
  become(STACKCHAN_VOICE_WORKING);
  if (stackchan_voice_port_run(job)) return true;
  become(fail("task"));
  return false;
}

int
stackchan_voice_state(void)
{
  return __atomic_load_n(&state, __ATOMIC_ACQUIRE);
}

const char *
stackchan_voice_report(void)
{
  static const char *const names[] = {"idle", "working", "done", "failed", "cut"};
  static char line[256];
  const int now = stackchan_voice_state();
  if (now == STACKCHAN_VOICE_WORKING || now == STACKCHAN_VOICE_IDLE) return names[now];
  snprintf(line, sizeof line,
           "%s,error:%s,kana_ms:%d,first_ms:%d,speech_ms:%d,spent_ms:%d,late:%d,stack_free:%d,internal_free:%d,internal_least:%d",
           names[now], problem, (int)(timing.reading / 1000), timing.first_ms, timing.samples / (HYO_SPEAK_RATE / 1000), timing.spent_ms, timing.late,
           timing.stack_free, timing.internal_free, timing.internal_least);
  return line;
}
