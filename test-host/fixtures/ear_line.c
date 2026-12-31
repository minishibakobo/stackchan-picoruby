#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "multicore_task.h"
#include "../../mrbgems/picoruby-stackchan-sound/aec/include/stackchan_aec.h"
#include "../../mrbgems/picoruby-stackchan-sound/engine/stackchan_voice_port.h"
#include "../../mrbgems/picoruby-stackchan_logic/include/stackchan_desk.h"
#include "../../mrbgems/picoruby-stackchan-live/include/stackchan_live.h"
#include "spinel_mrbgem/stackchan_logic.h"
#include "../../mrbgems/picoruby-stackchan-sound/include/stackchan_ear.h"
#include "../../mrbgems/picoruby-stackchan-sound/include/stackchan_ear_port.h"

#define LINE STACKCHAN_EAR_LINE_FRAMES

static int16_t out48[LINE], in48[LINE], late48[1 << 14];
static bool ducked, locked, shut_midway;
static int rank = -1, waited_ms = 32, filter, filled, lag48, sounding, ducks, releases, cuts, aec_runs, aec_opens, lives;
static uint32_t line_at, live_from;
static int64_t now_us;
static void (*job)(void);

void *stackchan_ear_port_alloc(size_t bytes, bool internal) { (void)internal; return calloc(1, bytes); }
bool stackchan_ear_port_sounding(void) { return sounding; }
int stackchan_ear_port_waited_ms(void) { return waited_ms; }
void stackchan_ear_port_rank(int now) { rank = now; }
void stackchan_ear_port_duck(int on) { *(on ? &ducks : &releases) += 1; ducked = on; }
void stackchan_ear_port_cut(void) { cuts++; sounding = 0; }
void stackchan_ear_port_sleep_ms(int ms) { if (locked) exit(8); now_us += ms * 1000; if (shut_midway && ms == 1) stackchan_ear_stop(); }
void MULTICORE_lock(multicore_lock_t *lock) { (void)lock; if (locked) exit(9); locked = true; }
void MULTICORE_unlock(multicore_lock_t *lock) { (void)lock; locked = false; }
int64_t stackchan_ear_port_now_us(void) { return now_us += 7; }
void stackchan_ear_port_line(char *out, size_t room) { snprintf(out, room, "isr_core:1"); }

bool stackchan_aec_open(int level, int filter_length) { (void)level; filter = filter_length; aec_opens++; return true; }
void stackchan_aec_close(void) { aec_opens--; }

void
stackchan_aec_run(int16_t *mic, int16_t *reference, int16_t *cleaned)
{
  if (locked) exit(8);
  aec_runs++;
  for (int i = 0; i < STACKCHAN_EAR_FRAMES; i++) cleaned[i] = (int16_t)(mic[i] - reference[i] / 2);
}

void
stackchan_live_hear(const uint8_t *block, size_t size, uint32_t time_ms)
{
  if (locked) exit(8);
  fwrite(block, 1, size, stdout);
  if (!lives++) live_from = time_ms;
}

bool stackchan_voice_port_run(void (*run)(void)) { job = run; return true; }

static void
through_the_air(int16_t sample)
{
  late48[line_at % (1 << 14)] = sample;
  out48[filled] = sample;
  in48[filled] = line_at >= (uint32_t)lag48 ? late48[(line_at - lag48) % (1 << 14)] / 2 : 0;
  line_at++;
  if (++filled < LINE) return;
  filled = 0;
  stackchan_ear_chunk(in48, out48);
}

bool
stackchan_voice_port_write(const int16_t *samples, int count, int rate)
{
  for (int i = 0; i < count; i++)
    for (int copy = 0; copy < 48000 / rate; copy++) through_the_air(samples[i]);
  return true;
}

void
stackchan_voice_port_finish(void)
{
  for (int i = 0; i < 48000; i++) through_the_air(0);
}

static int
probe(void)
{
  if (stackchan_ear_probe()) return 2;
  stackchan_ear_start(false);
  if (!stackchan_ear_probe() || stackchan_ear_probe()) return 3;
  job();
  puts(stackchan_ear_report());
  return 0;
}

static int
listen(int argc, char **argv)
{
  static int16_t pairs[2 * LINE], mic[LINE], reference[LINE];
  uint8_t part[1980];
  size_t bytes;
  const int reads = atoi(argv[2]);
  sounding = atoi(argv[3]);
  if (getenv("WAITED_MS")) waited_ms = atoi(getenv("WAITED_MS"));
  for (int i = 4; i + 1 < argc; i += 2)
    if (!stackchan_ear_set(argv[i], atoi(argv[i + 1]))) return 4;
  stackchan_ear_chunk(mic, reference);
  if (stackchan_ear_read(part, sizeof part)) return 5;
  if (getenv("LIVE")) {
    STACKCHAN_ASK(NULL, live_open(40));
    STACKCHAN_ASK(NULL, live_linked(1));
    STACKCHAN_ASK(NULL, live_hear_setup());
    STACKCHAN_ASK(NULL, live_answer(STACKCHAN_LIVE_SOUND, true));
  }
  const int stops_at = getenv("LIVE") ? atoi(getenv("LIVE")) : -1;
  int chunks = 0;
  stackchan_ear_start(getenv("LIVE"));
  if (stackchan_ear_start(!getenv("LIVE"))) return 3;
  stackchan_ear_record(16000);
  while (fread(pairs, sizeof pairs, 1, stdin) == 1) {
    for (int i = 0; i < LINE; i++) {
      mic[i] = pairs[2 * i];
      reference[i] = pairs[2 * i + 1];
    }
    if (chunks++ == stops_at) STACKCHAN_ASK(NULL, live_close());
    stackchan_ear_chunk(mic, reference);
    while (reads && (bytes = stackchan_ear_read(part, sizeof part))) fwrite(part, 1, bytes, stdout);
  }
  while ((bytes = stackchan_ear_read(part, sizeof part))) fwrite(part, 1, bytes, stdout);
  size_t at = 0;
  FILE *kept = fopen(getenv("TAPE"), "wb");
  while ((bytes = stackchan_ear_tape(at, part, sizeof part))) {
    fwrite(part, 1, bytes, kept);
    at += bytes;
  }
  fclose(kept);
  fprintf(stderr, "%s,ducks:%d,cut_calls:%d,aec_runs:%d,rank:%d,lives:%d,live_from:%d,listening:%d,taps:%d\n", stackchan_ear_report(), ducks, cuts, aec_runs, rank, lives,
          (int)live_from, stackchan_ear_listening(), filter);
  stackchan_ear_stop();
  if (ducked) return 7;
  if (stackchan_ear_read(part, sizeof part) || stackchan_ear_tape(0, part, sizeof part)) return 6;
  return 0;
}

int
main(int argc, char **argv)
{
  if (!strcmp(argv[1], "listen")) return listen(argc, argv);
  lag48 = atoi(argv[2]);
  shut_midway = argc > 3;
  return probe();
}
