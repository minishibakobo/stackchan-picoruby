#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "../../mrbgems/picoruby-stackchan-sound/engine/stackchan_voice.c"

const uint32_t kana_dictionary[1];
const size_t kana_dictionary_bytes = 4;
int dictionary_result, kana_result;
static int allocations, most_kana = 60, left, sample = 1000, cut_after = -1, written, runs = 1, rate_seen, finished;
static bool cut, starts_in_the_job;
static int16_t loudest;
static int64_t now;

int
hyo_speak_open(void *work, const uint8_t *voice, int size)
{
  *(uint32_t *)work = 7;
  return voice[0] == 1 && size == 4 ? 0 : HYO_SPEAK_BAD_VOICE;
}

int32_t
hyo_speak_say(void *work, const char *kana)
{
  const int letters = (int)strlen(kana) / 3;
  if (*(uint32_t *)work != 7 || !letters || strstr(kana, "ャ")) return HYO_SPEAK_BAD_TEXT;
  if (letters > most_kana) return HYO_SPEAK_TOO_LONG;
  printf("say %s\n", kana);
  return left = 300;
}

int
hyo_speak_read(void *work, int16_t *pcm, int n)
{
  const int count = left < n ? left : n;
  (void)work;
  for (int i = 0; i < count; i++) pcm[i] = (int16_t)sample;
  left -= count;
  return count;
}

void *
stackchan_voice_port_alloc(size_t bytes)
{
  allocations++;
  return calloc(1, bytes);
}

bool
stackchan_voice_port_run(void (*body)(void))
{
  if (!runs) return false;
  if (starts_in_the_job) printf("again %d state %d\n", stackchan_voice_start("ア", 1000), stackchan_voice_state());
  body();
  return true;
}

bool
stackchan_voice_port_write(const int16_t *samples, int count, int rate)
{
  if (written == cut_after) cut = true;
  if (cut) return false;
  rate_seen = rate;
  if (abs(samples[0]) > abs(loudest)) loudest = samples[0];
  written++;
  now += 1000 + count;
  return true;
}

void
stackchan_voice_port_finish(void)
{
  finished++;
  cut = false;
}

bool stackchan_voice_port_was_cut(void) { return cut; }
int64_t stackchan_voice_port_now_us(void) { return now += 10; }

void
stackchan_voice_port_memory(int *stack_free, int *internal_free, int *internal_least)
{
  *stack_free = 1;
  *internal_free = 2;
  *internal_least = 3;
}

int
main(int argc, char **argv)
{
  int permille = 1000;
  for (int i = 1; i < argc; i++) {
    char *value = strchr(argv[i], '=');
    if (!value) {
      const bool started = stackchan_voice_start(argv[i], permille);
      printf("started %d allocations %d loudest %d rate %d finished %d\n%s\n", started, allocations, loudest, rate_seen, finished, stackchan_voice_report());
      loudest = 0;
      continue;
    }
    *value++ = 0;
    const int number = atoi(value);
    if (!strcmp(argv[i], "dictionary")) dictionary_result = number;
    if (!strcmp(argv[i], "kana")) kana_result = number;
    if (!strcmp(argv[i], "most")) most_kana = number;
    if (!strcmp(argv[i], "sample")) sample = number;
    if (!strcmp(argv[i], "permille")) permille = number;
    if (!strcmp(argv[i], "cut")) cut_after = number;
    if (!strcmp(argv[i], "runs")) runs = number;
    if (!strcmp(argv[i], "again")) starts_in_the_job = number;
  }
  return 0;
}
