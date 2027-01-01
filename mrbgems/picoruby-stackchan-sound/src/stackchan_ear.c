#include <stdio.h>
#include <string.h>

#include "spinel_mrbgem/stackchan_logic.h"
#include "stackchan_desk.h"

#include "../aec/include/stackchan_aec.h"
#include "../engine/overlay/src/stackchan_voice_port.h"
#include "../include/stackchan_duplex.h"
#include "../include/stackchan_ear.h"
#include "../include/stackchan_ear_port.h"

#define FRAMES        STACKCHAN_EAR_FRAMES
#define AEC           1
#define FRESH         2
#define RANK_SHIFT    2
#define NOISE_SAMPLES 128
#define PROBE_NOISE   12000
#define PROBE_WAIT_MS 2000
#define COMPARE_STEPS 16

typedef struct {
  int16_t mic[FRAMES], reference[FRAMES], voice[FRAMES], half[STACKCHAN_EAR_BLOCK_SAMPLES];
} frames_t;

static frames_t *frames;
static stackchan_resampler_t mic_down, reference_down, half_down;
static bool aec_open;
static stackchan_ear_listener_t listener;
static int aec_us, aec_us_max, chunk_us, chunk_us_max;

static int
took(int64_t from, int *most)
{
  const int us = (int)(stackchan_ear_port_now_us() - from);
  if (us > *most) *most = us;
  return us;
}

static void
start_afresh(void)
{
  aec_us_max = chunk_us_max = 0;
  stackchan_resample_init(&mic_down, STACKCHAN_RESAMPLE_48K_TO_16K);
  stackchan_resample_init(&reference_down, STACKCHAN_RESAMPLE_48K_TO_16K);
  stackchan_resample_init(&half_down, STACKCHAN_RESAMPLE_16K_TO_8K);
}

static void
cancel_echo(bool wanted)
{
  if (wanted && !aec_open) {
    intptr_t filter = 0;
    STACKCHAN_ASK(NULL, ear_filter(&filter));
    aec_open = stackchan_aec_open(1, (int)filter);
  }
  if (!wanted && aec_open) {
    stackchan_aec_close();
    aec_open = false;
  }
  if (!aec_open) {
    memcpy(frames->voice, frames->mic, sizeof frames->voice);
    return;
  }
  const int64_t from = stackchan_ear_port_now_us();
  stackchan_aec_run(frames->mic, frames->reference, frames->voice);
  aec_us = took(from, &aec_us_max);
}

void
stackchan_ear_chunk(const int16_t *mic, const int16_t *reference)
{
  const int64_t from = stackchan_ear_port_now_us();
  const int waited_ms = stackchan_ear_port_waited_ms();
  intptr_t turn = -1;
  STACKCHAN_ASK(NULL, ear_turn(waited_ms, &turn));
  if (turn < 0) return;
  stackchan_ear_port_rank((int)turn >> RANK_SHIFT);
  if (turn & FRESH) start_afresh();
  stackchan_resample(&mic_down, mic, STACKCHAN_EAR_LINE_FRAMES, frames->mic);
  stackchan_resample(&reference_down, reference, STACKCHAN_EAR_LINE_FRAMES, frames->reference);
  STACKCHAN_ASK(frames, ear_before());
  cancel_echo(turn & AEC);
  const stackchan_ear_listener_t call = __atomic_load_n(&listener, __ATOMIC_ACQUIRE);
  if (call) {
    call(frames->voice, FRAMES);
    chunk_us = took(from, &chunk_us_max);
    return;
  }
  stackchan_resample(&half_down, frames->voice, FRAMES, frames->half);
  const bool sounding = stackchan_ear_port_sounding();
  bool doubtful = false;
  STACKCHAN_ASK(frames->voice, ear_listen(sounding, &doubtful));
  for (int step = 0; doubtful && step < COMPARE_STEPS; step++) STACKCHAN_ASK(NULL, ear_compare(step, &doubtful));
  STACKCHAN_ASK(NULL, ear_after(sounding));
  chunk_us = took(from, &chunk_us_max);
}

bool
stackchan_ear_start(void)
{
  bool started = false;
  if (!frames) frames = stackchan_ear_port_alloc(sizeof *frames, true);
  if (!frames) return false;
  STACKCHAN_ASK(NULL, ear_start(&started));
  return started;
}

void
stackchan_ear_stop(void)
{
  bool stopped;
  STACKCHAN_ASK(NULL, ear_stop(&stopped));
}

void
stackchan_ear_send_to(stackchan_ear_listener_t to)
{
  __atomic_store_n(&listener, to, __ATOMIC_RELEASE);
}

bool
stackchan_ear_listening(void)
{
  bool answer = false;
  STACKCHAN_ASK(NULL, ear_listening(&answer));
  return answer;
}

size_t
stackchan_ear_read(uint8_t *out, size_t room)
{
  intptr_t bytes = 0;
  STACKCHAN_ASK(out, ear_read(room, &bytes));
  return bytes;
}

bool
stackchan_ear_set(const char *name, int value)
{
  bool answer = false;
  STACKCHAN_ASK(NULL, ear_set(name, strlen(name), value, &answer));
  return answer;
}

bool
stackchan_ear_record(int samples)
{
  bool answer = false;
  STACKCHAN_ASK(NULL, ear_record(samples, &answer));
  return answer;
}

size_t
stackchan_ear_tape(size_t at, uint8_t *out, size_t room)
{
  intptr_t bytes = 0;
  STACKCHAN_ASK(out, ear_tape(at, room, &bytes));
  return bytes;
}

static bool
probe_heard(void)
{
  bool heard = false;
  STACKCHAN_ASK(NULL, probe_heard(&heard));
  return heard;
}

static void
find_delay(void)
{
  for (int lag = 0; lag <= STACKCHAN_EAR_LONGEST_DELAY; lag++) {
    STACKCHAN_ASK(NULL, probe_lag(lag));
    if (lag % 64 != 63) continue;
    if (!stackchan_ear_listening()) break;
    stackchan_ear_port_sleep_ms(1);
  }
  STACKCHAN_ASK(NULL, probe_score());
}

static void
probe(void)
{
  int16_t noise[NOISE_SAMPLES];
  bool recording = false;
  STACKCHAN_ASK(NULL, probe_begin(&recording));
  if (recording) {
    for (int sent = 0; sent < PROBE_NOISE; sent += NOISE_SAMPLES) {
      STACKCHAN_ASK(noise, probe_noise());
      if (!stackchan_voice_port_write(noise, NOISE_SAMPLES, 24000)) break;
    }
    stackchan_voice_port_finish();
    int waited = 0;
    while (!probe_heard() && stackchan_ear_listening() && waited < PROBE_WAIT_MS) {
      stackchan_ear_port_sleep_ms(20);
      waited += 20;
    }
    if (probe_heard()) find_delay();
  }
  STACKCHAN_ASK(NULL, probe_end());
}

bool
stackchan_ear_probe(void)
{
  bool started = false;
  const bool sounding = stackchan_ear_port_sounding();
  STACKCHAN_ASK(NULL, ear_probe(sounding, &started));
  if (!started) return false;
  if (stackchan_voice_port_run(probe)) return true;
  STACKCHAN_ASK(NULL, probe_end());
  return false;
}

const char *
stackchan_ear_report(void)
{
  static char line[384];
  char port[160];
  const char *report = "";
  size_t length = 0;
  stackchan_ear_port_line(port, sizeof port);
  stackchan_desk_open(NULL);
  const int raised = stackchan_logic_StackchanLogic_ear_report(aec_open, aec_us, aec_us_max, chunk_us, chunk_us_max, port, strlen(port), &report, &length);
  snprintf(line, sizeof line, "%.*s,raised:%d", (int)length, report, stackchan_desk_raised());
  stackchan_desk_close(raised);
  return line;
}

#if defined(PICORB_VM_MRUBY)
#include "mruby/stackchan_ear.c"
#endif
