#ifndef STACKCHAN_DUPLEX_H
#define STACKCHAN_DUPLEX_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#define STACKCHAN_DUPLEX_RATE         48000
#define STACKCHAN_DUPLEX_BLOCK_FRAMES 240
#define STACKCHAN_DUPLEX_DMA_BLOCKS   6
#define STACKCHAN_DUPLEX_RING_BYTES   16384
#define STACKCHAN_DUPLEX_RING_SAMPLES (STACKCHAN_DUPLEX_RING_BYTES / 2)
#define STACKCHAN_DUPLEX_READ_MOST    (STACKCHAN_DUPLEX_RING_SAMPLES / 2)
#define STACKCHAN_DUPLEX_GAIN_UNITY   32768
#define STACKCHAN_DUPLEX_GAIN_DUCKED  8231
#define STACKCHAN_DUPLEX_LEVELS       16

typedef struct {
  int16_t *play;
  int16_t *ref;
  int16_t *mic;
  int mic_slot;
  int32_t gain;

  uint32_t play_written, play_read, end_at, flush_to, flushes, flushes_seen;
  uint32_t sent, busy_until;
  uint32_t ref_claim, ref_head, received, mic_claim, mic_head, ear_at;
  bool flowing, cut;

  uint32_t skip, resync, starved, ear_drop;

  uint32_t heard, loudest;
  uint16_t means[3];
  uint8_t levels[STACKCHAN_DUPLEX_LEVELS];
  int level_now;
} stackchan_duplex_t;

typedef struct {
  uint32_t skip, resync, starved, ear_drop;
} stackchan_duplex_counts_t;

typedef enum {
  STACKCHAN_RESAMPLE_24K_TO_48K,
  STACKCHAN_RESAMPLE_8K_TO_48K,
  STACKCHAN_RESAMPLE_48K_TO_16K,
  STACKCHAN_RESAMPLE_16K_TO_8K,
  STACKCHAN_RESAMPLE_16K_TO_48K,
} stackchan_resample_kind_t;

#define STACKCHAN_RESAMPLE_HISTORY 128

typedef struct {
  const int16_t *taps;
  int count, up, down, phase;
  uint32_t at;
  int16_t history[2 * STACKCHAN_RESAMPLE_HISTORY];
} stackchan_resampler_t;

#ifdef __cplusplus
extern "C" {
#endif
void stackchan_duplex_init(stackchan_duplex_t *duplex, int16_t *play, int16_t *ref, int16_t *mic, int mic_slot);

void stackchan_duplex_on_sent(stackchan_duplex_t *duplex, int16_t *dma, uint32_t elapsed);
void stackchan_duplex_on_recv(stackchan_duplex_t *duplex, const int16_t *dma, uint32_t elapsed);

size_t stackchan_duplex_write(stackchan_duplex_t *duplex, const int16_t *samples, size_t count);
size_t stackchan_duplex_room(const stackchan_duplex_t *duplex);
void stackchan_duplex_end(stackchan_duplex_t *duplex);
void stackchan_duplex_flush(stackchan_duplex_t *duplex);
void stackchan_duplex_set_gain(stackchan_duplex_t *duplex, int32_t gain);
bool stackchan_duplex_drained(const stackchan_duplex_t *duplex);
int stackchan_duplex_level(const stackchan_duplex_t *duplex);

size_t stackchan_duplex_ready(const stackchan_duplex_t *duplex);
size_t stackchan_duplex_read(stackchan_duplex_t *duplex, int16_t *mic, int16_t *ref, size_t frames);
void stackchan_duplex_counts(const stackchan_duplex_t *duplex, stackchan_duplex_counts_t *counts);

void stackchan_resample_init(stackchan_resampler_t *resampler, stackchan_resample_kind_t kind);
size_t stackchan_resample(stackchan_resampler_t *resampler, const int16_t *in, size_t count, int16_t *out);
#ifdef __cplusplus
}
#endif
#endif
