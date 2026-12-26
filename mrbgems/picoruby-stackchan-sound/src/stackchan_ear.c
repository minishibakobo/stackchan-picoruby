#include <stdio.h>
#include <string.h>

#include "../aec/include/stackchan_aec.h"
#include "../engine/overlay/src/stackchan_voice_port.h"
#include "../include/stackchan_barge.h"
#include "../include/stackchan_duplex.h"
#include "../include/stackchan_ear.h"
#include "../include/stackchan_ear_port.h"

#define FRAMES        STACKCHAN_EAR_FRAMES
#define PAST_FRAMES   2048
#define EARLY         32
#define RING_BYTES    (STACKCHAN_EAR_BLOCKS * STACKCHAN_EAR_BLOCK_BYTES)
#define TAPE_BYTES    (2 * STACKCHAN_EAR_TAPE_SAMPLES * sizeof(int16_t))
#define PROBE_SAMPLES 12800
#define PROBE_NOISE   12000
#define PROBE_WINDOW  8000
#define PROBE_WAIT_MS 2000
#define PROBE_CLEAR   20

#define get(v)    __atomic_load_n(&(v), __ATOMIC_ACQUIRE)
#define put(v, x) __atomic_store_n(&(v), (x), __ATOMIC_RELEASE)

static const int16_t steps[89] = {
  7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31, 34, 37, 41, 45, 50, 55, 60, 66, 73, 80, 88, 97, 107, 118,
  130, 143, 157, 173, 190, 209, 230, 253, 279, 307, 337, 371, 408, 449, 494, 544, 598, 658, 724, 796, 876, 963, 1060,
  1166, 1282, 1411, 1552, 1707, 1878, 2066, 2272, 2499, 2749, 3024, 3327, 3660, 4026, 4428, 4871, 5358, 5894, 6484, 7132,
  7845, 8630, 9493, 10442, 11487, 12635, 13899, 15289, 16818, 18500, 20350, 22385, 24623, 27086, 29794, 32767
};
static const int8_t step_moves[8] = { -1, -1, -1, -1, 2, 4, 6, 8 };

static uint8_t *heard;
static int16_t *tape, *past, *mic16, *ref16, *clean;
static stackchan_resampler_t mic_down, ref_down, half_down;
static stackchan_barge_t barge;

static bool listening, probing;
static uint32_t starts, seen_starts;
static uint32_t written, taken;
static int predicted, step_index;
static bool gap;

static int want_aec, want_barge, delay, over_noise = 400, over_echo = 200, leak = 100;
static bool aec_open;
static int aec_us, aec_us_max, cleaned_level, reference_level, cuts, lost, probe_score;

static int tape_length, tape_at;

static uint32_t
root(uint64_t value)
{
  uint64_t bit = 1ull << 40, result = 0;
  while (bit > value) bit >>= 2;
  for (; bit; bit >>= 2) {
    if (value >= result + bit) {
      value -= result + bit;
      result = (result >> 1) + bit;
    } else {
      result >>= 1;
    }
  }
  return (uint32_t)result;
}

static int
loudness(const int16_t *samples, int count)
{
  uint64_t sum = 0;
  for (int i = 0; i < count; i++) sum += (uint32_t)(samples[i] * samples[i]);
  return (int)root(sum / count);
}

static int
code_of(int sample)
{
  const int step = steps[step_index];
  int diff = sample - predicted;
  int code = 0;
  int change = step >> 3;
  if (diff < 0) {
    code = 8;
    diff = -diff;
  }
  if (diff >= step) {
    code |= 4;
    diff -= step;
    change += step;
  }
  if (diff >= step >> 1) {
    code |= 2;
    diff -= step >> 1;
    change += step >> 1;
  }
  if (diff >= step >> 2) {
    code |= 1;
    change += step >> 2;
  }
  predicted += code & 8 ? -change : change;
  if (predicted > 32767) predicted = 32767;
  if (predicted < -32768) predicted = -32768;
  step_index += step_moves[code & 7];
  if (step_index < 0) step_index = 0;
  if (step_index > 88) step_index = 88;
  return code;
}

static void
keep_block(const int16_t *samples, uint8_t flags)
{
  if (written - get(taken) >= STACKCHAN_EAR_BLOCKS) {
    lost++;
    gap = true;
    return;
  }
  uint8_t *block = heard + (written % STACKCHAN_EAR_BLOCKS) * STACKCHAN_EAR_BLOCK_BYTES;
  block[0] = (uint8_t)predicted;
  block[1] = (uint8_t)((unsigned)predicted >> 8);
  block[2] = (uint8_t)step_index;
  block[3] = flags | (gap ? STACKCHAN_EAR_GAP : 0);
  gap = false;
  for (int i = 0; i < STACKCHAN_EAR_BLOCK_SAMPLES; i += 2) {
    const int low = code_of(samples[i]);
    block[4 + i / 2] = (uint8_t)(low | code_of(samples[i + 1]) << 4);
  }
  put(written, written + 1);
}

static void
record_tape(void)
{
  const int length = get(tape_length);
  int at = get(tape_at);
  if (at >= length) return;
  const int take = length - at < FRAMES ? length - at : FRAMES;
  memcpy(tape + at, mic16, take * sizeof *tape);
  memcpy(tape + length + at, ref16, take * sizeof *tape);
  put(tape_at, at + take);
}

static const int16_t *
aligned_reference(void)
{
  const int later = get(delay) - EARLY;
  memmove(past, past + FRAMES, (PAST_FRAMES - FRAMES) * sizeof *past);
  memcpy(past + PAST_FRAMES - FRAMES, ref16, FRAMES * sizeof *past);
  return past + PAST_FRAMES - FRAMES - (later > 0 ? later : 0);
}

static const int16_t *
cancelled(const int16_t *reference)
{
  const bool wanted = get(want_aec) != 0;
  if (wanted && !aec_open) aec_open = stackchan_aec_open(1);
  if (!wanted && aec_open) {
    stackchan_aec_close();
    aec_open = false;
  }
  if (!aec_open) return mic16;
  const int64_t from = stackchan_ear_port_now_us();
  memcpy(ref16, reference, FRAMES * sizeof *ref16);
  stackchan_aec_run(mic16, ref16, clean);
  aec_us = (int)(stackchan_ear_port_now_us() - from);
  if (aec_us > aec_us_max) aec_us_max = aec_us;
  return clean;
}

static void
answer(stackchan_barge_action_t action)
{
  if (action == STACKCHAN_BARGE_DUCK) stackchan_ear_port_duck(true);
  if (action == STACKCHAN_BARGE_RELEASE) stackchan_ear_port_duck(false);
  if (action != STACKCHAN_BARGE_CUT) return;
  cuts++;
  stackchan_ear_port_cut();
  stackchan_ear_port_duck(false);
}

static void
begin(void)
{
  stackchan_resample_init(&mic_down, STACKCHAN_RESAMPLE_48K_TO_16K);
  stackchan_resample_init(&ref_down, STACKCHAN_RESAMPLE_48K_TO_16K);
  stackchan_resample_init(&half_down, STACKCHAN_RESAMPLE_16K_TO_8K);
  memset(past, 0, PAST_FRAMES * sizeof *past);
  stackchan_barge_init(&barge);
  predicted = step_index = 0;
  gap = false;
}

void
stackchan_ear_chunk(const int16_t *mic, const int16_t *reference)
{
  if (!get(listening)) return;
  if (seen_starts != get(starts)) {
    seen_starts = get(starts);
    begin();
  }
  stackchan_resample(&mic_down, mic, STACKCHAN_EAR_LINE_FRAMES, mic16);
  stackchan_resample(&ref_down, reference, STACKCHAN_EAR_LINE_FRAMES, ref16);
  record_tape();
  const int16_t *aligned = aligned_reference();
  reference_level = loudness(aligned, FRAMES);
  const int16_t *voice = cancelled(aligned);
  cleaned_level = loudness(voice, FRAMES);

  const bool sounding = stackchan_ear_port_sounding();
  barge.over_noise = get(over_noise);
  barge.over_echo = get(over_echo);
  barge.leak = get(leak);
  const stackchan_barge_action_t action = stackchan_barge_feed(&barge, cleaned_level, reference_level, sounding);
  if (get(want_barge) && !get(probing)) answer(action);

  int16_t half[STACKCHAN_EAR_BLOCK_SAMPLES];
  stackchan_resample(&half_down, voice, FRAMES, half);
  keep_block(half, (barge.speech ? STACKCHAN_EAR_SPEECH : 0) | (sounding ? STACKCHAN_EAR_SOUNDING : 0));
}

bool
stackchan_ear_open(void)
{
  if (!heard) heard = stackchan_ear_port_alloc(RING_BYTES, false);
  if (!tape) tape = stackchan_ear_port_alloc(TAPE_BYTES, false);
  if (!past) past = stackchan_ear_port_alloc(PAST_FRAMES * sizeof *past, false);
  if (!mic16) mic16 = stackchan_ear_port_alloc(FRAMES * sizeof *mic16, true);
  if (!ref16) ref16 = stackchan_ear_port_alloc(FRAMES * sizeof *ref16, true);
  if (!clean) clean = stackchan_ear_port_alloc(FRAMES * sizeof *clean, true);
  return heard && tape && past && mic16 && ref16 && clean;
}

bool
stackchan_ear_start(void)
{
  if (get(listening)) return true;
  if (!stackchan_ear_open()) return false;
  put(taken, get(written));
  put(starts, starts + 1);
  put(listening, true);
  return true;
}

void
stackchan_ear_stop(void)
{
  if (!get(listening)) return;
  put(listening, false);
  put(tape_length, 0);
  stackchan_ear_port_sleep_ms(40);
  stackchan_ear_port_duck(false);
  put(taken, get(written));
  memset(heard, 0, RING_BYTES);
  memset(tape, 0, TAPE_BYTES);
}

bool
stackchan_ear_listening(void)
{
  return get(listening);
}

size_t
stackchan_ear_read(uint8_t *out, size_t room)
{
  size_t bytes = 0;
  if (!get(listening)) return 0;
  while (bytes + STACKCHAN_EAR_BLOCK_BYTES <= room && taken != get(written)) {
    memcpy(out + bytes, heard + (taken % STACKCHAN_EAR_BLOCKS) * STACKCHAN_EAR_BLOCK_BYTES, STACKCHAN_EAR_BLOCK_BYTES);
    put(taken, taken + 1);
    bytes += STACKCHAN_EAR_BLOCK_BYTES;
  }
  return bytes;
}

bool
stackchan_ear_set(const char *name, int value)
{
  const struct {
    const char *name;
    int *setting;
    int most;
  } settings[] = {
    { "aec", &want_aec, 1 },
    { "barge", &want_barge, 1 },
    { "delay", &delay, STACKCHAN_EAR_LONGEST_DELAY },
    { "over_noise", &over_noise, 10000 },
    { "over_echo", &over_echo, 10000 },
    { "leak", &leak, 1000 },
  };
  for (size_t i = 0; i < sizeof settings / sizeof *settings; i++) {
    if (strcmp(settings[i].name, name)) continue;
    if (value < 0 || value > settings[i].most) return false;
    put(*settings[i].setting, value);
    return true;
  }
  return false;
}

bool
stackchan_ear_record(int samples)
{
  if (!get(listening) || samples < 1 || samples > STACKCHAN_EAR_TAPE_SAMPLES) return false;
  if (get(tape_at) < get(tape_length)) return false;
  put(tape_length, 0);
  put(tape_at, 0);
  put(tape_length, samples);
  return true;
}

size_t
stackchan_ear_tape(size_t at, const uint8_t **part, size_t room)
{
  const int length = get(tape_length);
  if (!length || get(tape_at) < length) return 0;
  const size_t bytes = 2 * (size_t)length * sizeof *tape;
  if (at >= bytes) return 0;
  *part = (const uint8_t *)tape + at;
  return room < bytes - at ? room : bytes - at;
}

static void
find_delay(void)
{
  const int16_t *mic = tape;
  const int16_t *reference = tape + PROBE_SAMPLES;
  int from = 0;
  while (from < PROBE_SAMPLES - PROBE_WINDOW - STACKCHAN_EAR_LONGEST_DELAY - 1 && reference[from] == 0) from++;
  int64_t best = 0;
  int best_lag = 0;
  uint64_t mic_energy = 1, reference_energy = 1;
  for (int lag = 0; lag <= STACKCHAN_EAR_LONGEST_DELAY; lag++) {
    int64_t sum = 0;
    for (int i = 0; i < PROBE_WINDOW; i++) sum += (int32_t)mic[from + i + lag] * reference[from + i];
    if (sum < 0) sum = -sum;
    if (sum > best) {
      best = sum;
      best_lag = lag;
    }
    if (lag % 64 == 63) stackchan_ear_port_sleep_ms(1);
  }
  for (int i = 0; i < PROBE_WINDOW; i++) {
    mic_energy += (uint32_t)(mic[from + i + best_lag] * mic[from + i + best_lag]);
    reference_energy += (uint32_t)(reference[from + i] * reference[from + i]);
  }
  probe_score = (int)(best * 100 / (int64_t)((uint64_t)root(mic_energy) * root(reference_energy) + 1));
  if (probe_score >= PROBE_CLEAR) put(delay, best_lag);
}

static void
probe(void)
{
  int16_t noise[128];
  uint32_t seed = 1;
  probe_score = -1;
  if (stackchan_ear_record(PROBE_SAMPLES)) {
    for (int sent = 0; sent < PROBE_NOISE; sent += 128) {
      for (int i = 0; i < 128; i++) {
        seed = seed * 1664525u + 1013904223u;
        noise[i] = (int16_t)((int32_t)seed >> 19);
      }
      if (!stackchan_voice_port_write(noise, 128, 24000)) break;
    }
    stackchan_voice_port_finish();
    int waited = 0;
    while (get(listening) && get(tape_at) < PROBE_SAMPLES && waited < PROBE_WAIT_MS) {
      stackchan_ear_port_sleep_ms(20);
      waited += 20;
    }
    if (get(tape_length) == PROBE_SAMPLES && get(tape_at) == PROBE_SAMPLES) find_delay();
  }
  put(probing, false);
}

bool
stackchan_ear_probe(void)
{
  if (!get(listening) || get(probing) || stackchan_ear_port_sounding()) return false;
  put(probing, true);
  if (stackchan_voice_port_run(probe)) return true;
  put(probing, false);
  return false;
}

const char *
stackchan_ear_report(void)
{
  static char line[320];
  char port[140];
  stackchan_ear_port_line(port, sizeof port);
  snprintf(line, sizeof line,
           "%s,aec:%d,barge:%d,delay:%d,probe:%d,aec_us:%d,aec_us_max:%d,e:%d,r:%d,n:%d,cuts:%d,lost:%d,%s",
           get(probing) ? "probing" : get(listening) ? "on" : "off", aec_open, get(want_barge), get(delay), probe_score, aec_us,
           aec_us_max, cleaned_level, reference_level, barge.noise, cuts, lost, port);
  return line;
}

#if defined(PICORB_VM_MRUBY)
#include "mruby/stackchan_ear.c"
#endif
