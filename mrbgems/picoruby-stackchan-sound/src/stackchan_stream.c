#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "../include/stackchan_stream.h"
#include "../engine/overlay/src/stackchan_voice_port.h"

#define BLOCK_SAMPLES 128
#define BLOCK_BYTES   (BLOCK_SAMPLES / 2)
#define BLOCK_MS      16
#define SILENT_BLOCKS 14
#define LEVELS        16
#define QUEUED_BLOCKS 11
#define QUIET_PEAK    40

static const int16_t steps[89] = {
  7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31, 34, 37, 41, 45, 50, 55, 60, 66, 73, 80, 88, 97, 107, 118,
  130, 143, 157, 173, 190, 209, 230, 253, 279, 307, 337, 371, 408, 449, 494, 544, 598, 658, 724, 796, 876, 963, 1060,
  1166, 1282, 1411, 1552, 1707, 1878, 2066, 2272, 2499, 2749, 3024, 3327, 3660, 4026, 4428, 4871, 5358, 5894, 6484, 7132,
  7845, 8630, 9493, 10442, 11487, 12635, 13899, 15289, 16818, 18500, 20350, 22385, 24623, 27086, 29794, 32767
};
static const int8_t step_moves[8] = { -1, -1, -1, -1, 2, 4, 6, 8 };

static uint8_t *ring;
static uint32_t written, taken;
static bool finished, stopped, playing;
static int predicted, step_index, late, gone, played_blocks;

static uint8_t levels[LEVELS];
static uint32_t heard;
static int loudest = QUIET_PEAK;
static int level_now;

void
stackchan_sound_heard(const int16_t *samples, int count)
{
  int sum = 0;
  for (int i = 0; i < count; i++) sum += abs(samples[i]);
  const int mean = count ? sum / count : 0;
  loudest -= loudest / 512;
  if (loudest < QUIET_PEAK) loudest = QUIET_PEAK;
  if (mean > loudest) loudest = mean;
  levels[heard % LEVELS] = (uint8_t)(mean * 100 / loudest);
  heard++;
  __atomic_store_n(&level_now, heard > QUEUED_BLOCKS ? levels[(heard - 1 - QUEUED_BLOCKS) % LEVELS] : 0, __ATOMIC_RELEASE);
}

void
stackchan_sound_over(void)
{
  heard = 0;
  loudest = QUIET_PEAK;
  __atomic_store_n(&level_now, 0, __ATOMIC_RELEASE);
}

int
stackchan_sound_level(void)
{
  return __atomic_load_n(&level_now, __ATOMIC_ACQUIRE);
}

static int16_t
decode(int code)
{
  const int step = steps[step_index];
  int change = step >> 3;
  if (code & 4) change += step;
  if (code & 2) change += step >> 1;
  if (code & 1) change += step >> 2;
  predicted += code & 8 ? -change : change;
  if (predicted > 32767) predicted = 32767;
  if (predicted < -32768) predicted = -32768;
  step_index += step_moves[code & 7];
  if (step_index < 0) step_index = 0;
  if (step_index > 88) step_index = 88;
  return (int16_t)predicted;
}

static uint32_t
waiting(void)
{
  return __atomic_load_n(&written, __ATOMIC_ACQUIRE) - taken;
}

static bool
all_sent(void)
{
  return __atomic_load_n(&finished, __ATOMIC_ACQUIRE);
}

static bool
play_block(void)
{
  int16_t pcm[BLOCK_SAMPLES] = { 0 };
  const uint32_t have = waiting();
  const uint32_t take = have < BLOCK_BYTES ? have : BLOCK_BYTES;
  for (uint32_t i = 0; i < take; i++) {
    const uint8_t byte = ring[(taken + i) % STACKCHAN_STREAM_RING];
    pcm[2 * i] = decode(byte & 15);
    pcm[2 * i + 1] = decode(byte >> 4);
  }
  __atomic_store_n(&taken, taken + take, __ATOMIC_RELEASE);
  stackchan_sound_heard(pcm, BLOCK_SAMPLES);
  played_blocks += take > 0;
  return stackchan_voice_port_write(pcm, BLOCK_SAMPLES);
}

static bool
play_silence(void)
{
  static const int16_t silence[BLOCK_SAMPLES] = { 0 };
  stackchan_sound_heard(silence, BLOCK_SAMPLES);
  return stackchan_voice_port_write(silence, BLOCK_SAMPLES);
}

static bool
wait_for(uint32_t bytes)
{
  int quiet_ms = 0;
  uint32_t last = waiting();
  while (waiting() < bytes && !all_sent()) {
    if (!play_silence()) return false;
    quiet_ms += BLOCK_MS;
    if (waiting() != last) {
      last = waiting();
      quiet_ms = 0;
    }
    if (quiet_ms >= STACKCHAN_STREAM_GONE_MS) {
      gone = 1;
      return false;
    }
  }
  return true;
}

static void
play(void)
{
  if (wait_for(STACKCHAN_STREAM_AHEAD)) {
    for (;;) {
      if (__atomic_load_n(&stopped, __ATOMIC_ACQUIRE)) break;
      if (waiting() < BLOCK_BYTES && !all_sent()) {
        late++;
        if (!wait_for(STACKCHAN_STREAM_REFILL)) break;
      }
      if (!waiting() && all_sent()) break;
      if (!play_block()) break;
    }
  }
  for (int i = 0; i < SILENT_BLOCKS && play_silence(); i++) {
  }
  stackchan_sound_over();
  __atomic_store_n(&playing, false, __ATOMIC_RELEASE);
}

bool
stackchan_stream_open(void)
{
  if (stackchan_stream_playing()) return false;
  if (!ring) ring = stackchan_voice_port_alloc(STACKCHAN_STREAM_RING);
  if (!ring) return false;
  written = taken = 0;
  predicted = step_index = late = gone = played_blocks = 0;
  finished = stopped = false;
  __atomic_store_n(&playing, true, __ATOMIC_RELEASE);
  if (stackchan_voice_port_run(play)) return true;
  __atomic_store_n(&playing, false, __ATOMIC_RELEASE);
  return false;
}

int
stackchan_stream_push(const uint8_t *adpcm, int bytes)
{
  if (!stackchan_stream_playing() || finished) return -1;
  const uint32_t room = STACKCHAN_STREAM_RING - (written - __atomic_load_n(&taken, __ATOMIC_ACQUIRE));
  if ((uint32_t)bytes > room) return -1;
  const uint32_t at = written % STACKCHAN_STREAM_RING;
  const uint32_t first = (uint32_t)bytes < STACKCHAN_STREAM_RING - at ? (uint32_t)bytes : STACKCHAN_STREAM_RING - at;
  memcpy(ring + at, adpcm, first);
  memcpy(ring, adpcm + first, bytes - first);
  __atomic_store_n(&written, written + bytes, __ATOMIC_RELEASE);
  return (int)(room - bytes);
}

bool
stackchan_stream_finish(void)
{
  if (!stackchan_stream_playing()) return false;
  __atomic_store_n(&finished, true, __ATOMIC_RELEASE);
  return true;
}

bool
stackchan_stream_stop(void)
{
  __atomic_store_n(&stopped, true, __ATOMIC_RELEASE);
  return stackchan_stream_finish();
}

bool
stackchan_stream_playing(void)
{
  return __atomic_load_n(&playing, __ATOMIC_ACQUIRE);
}

const char *
stackchan_stream_report(void)
{
  static char line[80];
  snprintf(line, sizeof line, "%s,late:%d,gone:%d,played_ms:%d", stackchan_stream_playing() ? "playing" : "idle", late, gone,
           played_blocks * BLOCK_MS);
  return line;
}

#if defined(PICORB_VM_MRUBY)
#include "mruby/stackchan_stream.c"
#endif
