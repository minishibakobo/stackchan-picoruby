#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "../include/stackchan_adpcm.h"
#include "../include/stackchan_stream.h"
#include "../engine/overlay/src/stackchan_voice_port.h"

#define BLOCK_SAMPLES 128
#define BLOCK_BYTES   (BLOCK_SAMPLES / 2)
#define BLOCK_MS      16
#define SILENT_BLOCKS 14
#define STREAM_RATE   8000

static uint8_t *ring;
static uint32_t written, taken;
static bool finished, stopped, playing;
static stackchan_adpcm_t adpcm;
static int late, gone, played_blocks, cut;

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
    pcm[2 * i] = stackchan_adpcm_decode(&adpcm, byte & 15);
    pcm[2 * i + 1] = stackchan_adpcm_decode(&adpcm, byte >> 4);
  }
  __atomic_store_n(&taken, taken + take, __ATOMIC_RELEASE);
  played_blocks += take > 0;
  return stackchan_voice_port_write(pcm, BLOCK_SAMPLES, STREAM_RATE);
}

static bool
play_silence(void)
{
  static const int16_t silence[BLOCK_SAMPLES] = { 0 };
  return stackchan_voice_port_write(silence, BLOCK_SAMPLES, STREAM_RATE);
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
  cut = stackchan_voice_port_was_cut();
  stackchan_voice_port_finish();
  __atomic_store_n(&playing, false, __ATOMIC_RELEASE);
}

bool
stackchan_stream_open(void)
{
  if (stackchan_stream_playing()) return false;
  if (!ring) ring = stackchan_voice_port_alloc(STACKCHAN_STREAM_RING);
  if (!ring) return false;
  written = taken = 0;
  adpcm = (stackchan_adpcm_t){ 0 };
  late = gone = played_blocks = cut = 0;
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
  snprintf(line, sizeof line, "%s,late:%d,gone:%d,played_ms:%d,cut:%d", stackchan_stream_playing() ? "playing" : "idle", late,
           gone, played_blocks * BLOCK_MS, cut);
  return line;
}

#if defined(PICORB_VM_MRUBY)
#include "mruby/stackchan_stream.c"
#endif
