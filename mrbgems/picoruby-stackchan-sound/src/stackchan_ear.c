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
#define NOISE_SAMPLES 128
#define PROBE_NOISE   12000
#define PROBE_WAIT_MS 2000

typedef struct {
  int16_t mic[FRAMES], reference[FRAMES], voice[FRAMES], half[STACKCHAN_EAR_BLOCK_SAMPLES];
} frames_t;

static frames_t *frames;
static stackchan_resampler_t mic_down, reference_down, half_down;
static bool aec_open;
static int aec_us, aec_us_max;

static void
fresh_filters(void)
{
  stackchan_resample_init(&mic_down, STACKCHAN_RESAMPLE_48K_TO_16K);
  stackchan_resample_init(&reference_down, STACKCHAN_RESAMPLE_48K_TO_16K);
  stackchan_resample_init(&half_down, STACKCHAN_RESAMPLE_16K_TO_8K);
}

static void
cancel_echo(bool wanted)
{
  if (wanted && !aec_open) aec_open = stackchan_aec_open(1);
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
  aec_us = (int)(stackchan_ear_port_now_us() - from);
  if (aec_us > aec_us_max) aec_us_max = aec_us;
}

void
stackchan_ear_chunk(const int16_t *mic, const int16_t *reference)
{
  intptr_t turn = -1;
  stackchan_desk_open(NULL);
  stackchan_desk_close(stackchan_logic_StackchanLogic_ear_turn(&turn));
  if (turn < 0) return;
  if (turn & FRESH) fresh_filters();
  stackchan_resample(&mic_down, mic, STACKCHAN_EAR_LINE_FRAMES, frames->mic);
  stackchan_resample(&reference_down, reference, STACKCHAN_EAR_LINE_FRAMES, frames->reference);
  stackchan_desk_open(frames);
  stackchan_desk_close(stackchan_logic_StackchanLogic_ear_before());
  cancel_echo(turn & AEC);
  stackchan_resample(&half_down, frames->voice, FRAMES, frames->half);
  const bool sounding = stackchan_ear_port_sounding();
  stackchan_desk_open(frames->voice);
  stackchan_desk_close(stackchan_logic_StackchanLogic_ear_after(sounding));
}

bool
stackchan_ear_start(void)
{
  bool started = false;
  if (!frames) frames = stackchan_ear_port_alloc(sizeof *frames, true);
  if (!frames) return false;
  stackchan_desk_open(NULL);
  stackchan_desk_close(stackchan_logic_StackchanLogic_ear_start(&started));
  return started;
}

void
stackchan_ear_stop(void)
{
  bool stopped;
  stackchan_desk_open(NULL);
  stackchan_desk_close(stackchan_logic_StackchanLogic_ear_stop(&stopped));
}

bool
stackchan_ear_listening(void)
{
  bool answer = false;
  stackchan_desk_open(NULL);
  stackchan_desk_close(stackchan_logic_StackchanLogic_ear_listening(&answer));
  return answer;
}

size_t
stackchan_ear_read(uint8_t *out, size_t room)
{
  intptr_t bytes = 0;
  stackchan_desk_open(out);
  stackchan_desk_close(stackchan_logic_StackchanLogic_ear_read(room, &bytes));
  return bytes;
}

bool
stackchan_ear_set(const char *name, int value)
{
  bool answer = false;
  stackchan_desk_open(NULL);
  stackchan_desk_close(stackchan_logic_StackchanLogic_ear_set(name, strlen(name), value, &answer));
  return answer;
}

bool
stackchan_ear_record(int samples)
{
  bool answer = false;
  stackchan_desk_open(NULL);
  stackchan_desk_close(stackchan_logic_StackchanLogic_ear_record(samples, &answer));
  return answer;
}

size_t
stackchan_ear_tape(size_t at, uint8_t *out, size_t room)
{
  intptr_t bytes = 0;
  stackchan_desk_open(out);
  stackchan_desk_close(stackchan_logic_StackchanLogic_ear_tape(at, room, &bytes));
  return bytes;
}

static bool
probe_heard(void)
{
  bool heard = false;
  stackchan_desk_open(NULL);
  stackchan_desk_close(stackchan_logic_StackchanLogic_probe_heard(&heard));
  return heard;
}

static void
find_delay(void)
{
  for (int lag = 0; lag <= STACKCHAN_EAR_LONGEST_DELAY; lag++) {
    stackchan_desk_open(NULL);
    stackchan_desk_close(stackchan_logic_StackchanLogic_probe_lag(lag));
    if (lag % 64 == 63) stackchan_ear_port_sleep_ms(1);
  }
  stackchan_desk_open(NULL);
  stackchan_desk_close(stackchan_logic_StackchanLogic_probe_score());
}

static void
probe(void)
{
  int16_t noise[NOISE_SAMPLES];
  bool recording = false;
  stackchan_desk_open(NULL);
  stackchan_desk_close(stackchan_logic_StackchanLogic_probe_begin(&recording));
  if (recording) {
    for (int sent = 0; sent < PROBE_NOISE; sent += NOISE_SAMPLES) {
      stackchan_desk_open(noise);
      stackchan_desk_close(stackchan_logic_StackchanLogic_probe_noise());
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
  stackchan_desk_open(NULL);
  stackchan_desk_close(stackchan_logic_StackchanLogic_probe_end());
}

bool
stackchan_ear_probe(void)
{
  bool started = false;
  const bool sounding = stackchan_ear_port_sounding();
  stackchan_desk_open(NULL);
  stackchan_desk_close(stackchan_logic_StackchanLogic_ear_probe(sounding, &started));
  if (!started) return false;
  if (stackchan_voice_port_run(probe)) return true;
  stackchan_desk_open(NULL);
  stackchan_desk_close(stackchan_logic_StackchanLogic_probe_end());
  return false;
}

const char *
stackchan_ear_report(void)
{
  static char line[320];
  char port[140];
  const char *report = "";
  size_t length = 0;
  stackchan_ear_port_line(port, sizeof port);
  stackchan_desk_open(NULL);
  const int raised = stackchan_logic_StackchanLogic_ear_report(aec_open, aec_us, aec_us_max, port, strlen(port), &report, &length);
  snprintf(line, sizeof line, "%.*s,raised:%d", (int)length, report, stackchan_desk_raised());
  stackchan_desk_close(raised);
  return line;
}

#if defined(PICORB_VM_MRUBY)
#include "mruby/stackchan_ear.c"
#endif
