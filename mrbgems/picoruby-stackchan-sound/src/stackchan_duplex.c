#if defined(__GNUC__) && !defined(__clang__)
#pragma GCC optimize("O3")
#endif

#include <string.h>

#include "../include/stackchan_duplex.h"

#define BLOCK       STACKCHAN_DUPLEX_BLOCK_FRAMES
#define DMA_BLOCKS  STACKCHAN_DUPLEX_DMA_BLOCKS
#define RING        STACKCHAN_DUPLEX_RING_SAMPLES
#define MASK        (RING - 1)
#define LEVELS      STACKCHAN_DUPLEX_LEVELS
#define LEVEL_DELAY DMA_BLOCKS
#define QUIET_PEAK  (40u << 8)
#define PEAK_FADE   1600
#define READ_TRIES  4
#define HISTORY     STACKCHAN_RESAMPLE_HISTORY
#define TAP_BITS    14

static const int16_t up2_taps[64] = {
  -2, 7, -16, 34, -61, 102, -160, 237, -339, 470, -637, 854,
  -1149, 1597, -2451, 5343, 14248, -2391, 1037, -506, 230, -73, -18, 66,
  -86, 89, -80, 65, -49, 33, -20, 10, 10, -20, 33, -49,
  65, -80, 89, -86, 66, -18, -73, 230, -506, 1037, -2391, 14248,
  5343, -2451, 1597, -1149, 854, -637, 470, -339, 237, -160, 102, -61,
  34, -16, 7, -2,
};
static const int16_t up6_taps[144] = {
  -8, 24, -50, 89, -143, 212, -299, 407, -541, 721, -1020, 1836,
  15797, -828, 227, -28, -55, 86, -90, 79, -62, 43, -26, 13,
  -11, 31, -65, 119, -197, 307, -456, 659, -946, 1391, -2248, 5146,
  14442, -2573, 1209, -669, 383, -215, 114, -54, 21, -5, -1, 2,
  -11, 30, -64, 120, -205, 330, -508, 765, -1149, 1785, -3119, 8681,
  11944, -3307, 1746, -1063, 674, -427, 264, -156, 86, -44, 19, -7,
  -7, 19, -44, 86, -156, 264, -427, 674, -1063, 1746, -3307, 11944,
  8681, -3119, 1785, -1149, 765, -508, 330, -205, 120, -64, 30, -11,
  2, -1, -5, 21, -54, 114, -215, 383, -669, 1209, -2573, 14442,
  5146, -2248, 1391, -946, 659, -456, 307, -197, 119, -65, 31, -11,
  13, -26, 43, -62, 79, -90, 86, -55, -28, 227, -828, 15797,
  1836, -1020, 721, -541, 407, -299, 212, -143, 89, -50, 24, -8,
};
static const int16_t down3_taps[96] = {
  1, 3, 3, -2, -6, -6, 1, 11, 13, 2, -16, -23,
  -8, 20, 36, 19, -22, -52, -38, 19, 71, 64, -9, -91,
  -101, -12, 108, 148, 50, -120, -207, -108, 120, 280, 198, -101,
  -373, -338, 49, 498, 575, 75, -708, -1084, -426, 1314, 3450, 4916,
  4914, 3450, 1314, -426, -1084, -708, 75, 575, 498, 49, -338, -373,
  -101, 198, 280, 120, -108, -207, -120, 50, 148, 108, -12, -101,
  -91, -9, 64, 71, 19, -38, -52, -22, 19, 36, 20, -8,
  -23, -16, 2, 13, 11, 1, -6, -6, -2, 3, 3, 1,
};
static const int16_t up3_taps[96] = {
  3, -6, 3, 6, -24, 57, -114, 192, -303, 444, -621, 840,
  -1119, 1494, -2124, 3942, 14742, -1278, 225, 147, -303, 360, -360, 324,
  -273, 213, -156, 108, -69, 39, -18, 9, 9, -18, 33, -48,
  60, -66, 57, -27, -36, 150, -324, 594, -1014, 1725, -3252, 10350,
  10350, -3252, 1725, -1014, 594, -324, 150, -36, -27, 57, -66, 60,
  -48, 33, -18, 9, 9, -18, 39, -69, 108, -156, 213, -273,
  324, -360, 360, -303, 147, 225, -1278, 14748, 3942, -2124, 1494, -1119,
  840, -621, 444, -303, 192, -114, 57, -24, 6, 3, -6, 3,
};
static const int16_t down2_taps[64] = {
  3, 2, -7, -6, 12, 15, -16, -29, 17, 49, -11, -75,
  -5, 106, 37, -137, -88, 162, 164, -174, -269, 162, 409, -109,
  -597, -14, 868, 278, -1344, -967, 2835, 6919, 6923, 2835, -967, -1344,
  278, 868, -14, -597, -109, 409, 162, -269, -174, 164, 162, -88,
  -137, 37, 106, -5, -75, -11, 49, 17, -29, -16, 15, 12,
  -6, -7, 2, 3,
};

static uint32_t
load(const uint32_t *value)
{
  return __atomic_load_n(value, __ATOMIC_ACQUIRE);
}

static void
publish(uint32_t *value, uint32_t next)
{
  __atomic_store_n(value, next, __ATOMIC_RELEASE);
}

static void
count(uint32_t *value, uint32_t more)
{
  __atomic_fetch_add(value, more, __ATOMIC_RELAXED);
}

static void
claim(uint32_t *value, uint32_t end)
{
  __atomic_store_n(value, end, __ATOMIC_RELAXED);
  __atomic_thread_fence(__ATOMIC_RELEASE);
}

static void
ring_zero(int16_t *ring, uint32_t at, uint32_t blocks)
{
  if (blocks > RING / BLOCK) {
    memset(ring, 0, STACKCHAN_DUPLEX_RING_BYTES);
    return;
  }
  for (uint32_t i = 0; i < blocks * BLOCK; i++) ring[(at + i) & MASK] = 0;
}

static void
ring_get(const int16_t *ring, uint32_t at, int16_t *out, size_t frames)
{
  const size_t from = at & MASK;
  const size_t first = frames < RING - from ? frames : RING - from;
  memcpy(out, ring + from, first * sizeof *out);
  memcpy(out + first, ring, (frames - first) * sizeof *out);
}

static void
count_gap(stackchan_duplex_t *duplex, uint32_t elapsed)
{
  if (elapsed >= DMA_BLOCKS) count(&duplex->resync, 1);
  else if (elapsed > 1) count(&duplex->skip, elapsed - 1);
}

static void
hear_level(stackchan_duplex_t *duplex, uint32_t mean)
{
  duplex->means[duplex->heard % 3] = (uint16_t)mean;
  const uint32_t smooth = ((uint32_t)duplex->means[0] + duplex->means[1] + duplex->means[2]) / 3 << 8;
  duplex->loudest -= duplex->loudest / PEAK_FADE;
  if (duplex->loudest < QUIET_PEAK) duplex->loudest = QUIET_PEAK;
  if (smooth > duplex->loudest) duplex->loudest = smooth;
  duplex->levels[duplex->heard % LEVELS] = (uint8_t)(smooth * 100 / duplex->loudest);
  duplex->heard++;
  const int now = duplex->heard > LEVEL_DELAY ? duplex->levels[(duplex->heard - 1 - LEVEL_DELAY) % LEVELS] : 0;
  __atomic_store_n(&duplex->level_now, now, __ATOMIC_RELEASE);
}

void
stackchan_duplex_init(stackchan_duplex_t *duplex, int16_t *play, int16_t *ref, int16_t *mic, int mic_slot)
{
  memset(duplex, 0, sizeof *duplex);
  memset(ref, 0, STACKCHAN_DUPLEX_RING_BYTES);
  memset(mic, 0, STACKCHAN_DUPLEX_RING_BYTES);
  duplex->play = play;
  duplex->ref = ref;
  duplex->mic = mic;
  duplex->mic_slot = mic_slot ? 1 : 0;
  duplex->gain = STACKCHAN_DUPLEX_GAIN_UNITY;
  duplex->loudest = QUIET_PEAK;
  duplex->ref_claim = duplex->ref_head = DMA_BLOCKS * BLOCK;
}

void
stackchan_duplex_on_sent(stackchan_duplex_t *duplex, int16_t *dma, uint32_t elapsed)
{
  if (!elapsed) elapsed = 1;
  const uint32_t done = duplex->sent;
  const uint32_t missed = elapsed - 1;
  const uint32_t target = done + missed + DMA_BLOCKS;
  const uint32_t at = target * BLOCK;

  claim(&duplex->ref_claim, at + BLOCK);
  ring_zero(duplex->ref, (done + DMA_BLOCKS) * BLOCK, missed);
  count_gap(duplex, elapsed);

  uint32_t read = duplex->play_read;
  const uint32_t flushes = load(&duplex->flushes);
  if (flushes != duplex->flushes_seen) {
    duplex->flushes_seen = flushes;
    const uint32_t to = load(&duplex->flush_to);
    if ((int32_t)(to - read) > 0) read = to;
    duplex->flowing = duplex->cut = false;
  }

  const uint32_t have = load(&duplex->play_written) - read;
  const uint32_t take = have < BLOCK ? have : BLOCK;
  const int32_t gain = __atomic_load_n(&duplex->gain, __ATOMIC_RELAXED);
  uint32_t sum = 0;
  for (uint32_t i = 0; i < BLOCK; i++) {
    const int16_t sample = i < take ? (int16_t)((duplex->play[(read + i) & MASK] * gain + 16384) >> 15) : 0;
    dma[2 * i] = sample;
    dma[2 * i + 1] = sample;
    duplex->ref[(at + i) & MASK] = sample;
    sum += sample < 0 ? -sample : sample;
  }
  read += take;

  if (take) {
    if (duplex->cut) count(&duplex->starved, 1);
    duplex->cut = false;
    duplex->flowing = true;
    publish(&duplex->busy_until, target + 1);
  }
  if (take < BLOCK && duplex->flowing) {
    if (load(&duplex->end_at) == read) duplex->flowing = duplex->cut = false;
    else duplex->cut = true;
  }
  publish(&duplex->play_read, read);
  publish(&duplex->ref_head, at + BLOCK);

  if (!take && !duplex->flowing && (int32_t)(done - duplex->busy_until) >= 0) duplex->loudest = QUIET_PEAK;
  for (uint32_t i = 0; i < missed && i < LEVELS; i++) hear_level(duplex, 0);
  hear_level(duplex, sum / BLOCK);
  publish(&duplex->sent, done + elapsed);
}

void
stackchan_duplex_on_recv(stackchan_duplex_t *duplex, const int16_t *dma, uint32_t elapsed)
{
  if (!elapsed) elapsed = 1;
  const uint32_t done = duplex->received;
  const uint32_t missed = elapsed - 1;
  const uint32_t at = (done + missed) * BLOCK;

  claim(&duplex->mic_claim, at + BLOCK);
  ring_zero(duplex->mic, done * BLOCK, missed);
  count_gap(duplex, elapsed);
  for (uint32_t i = 0; i < BLOCK; i++) duplex->mic[(at + i) & MASK] = dma[2 * i + duplex->mic_slot];
  publish(&duplex->mic_head, at + BLOCK);
  duplex->received = done + elapsed;
}

size_t
stackchan_duplex_room(const stackchan_duplex_t *duplex)
{
  return RING - (load(&duplex->play_written) - load(&duplex->play_read));
}

size_t
stackchan_duplex_write(stackchan_duplex_t *duplex, const int16_t *samples, size_t count)
{
  const size_t room = stackchan_duplex_room(duplex);
  const size_t take = count < room ? count : room;
  const uint32_t written = duplex->play_written;
  const size_t at = written & MASK;
  const size_t first = take < RING - at ? take : RING - at;
  memcpy(duplex->play + at, samples, first * sizeof *samples);
  memcpy(duplex->play, samples + first, (take - first) * sizeof *samples);
  publish(&duplex->play_written, written + (uint32_t)take);
  return take;
}

void
stackchan_duplex_end(stackchan_duplex_t *duplex)
{
  publish(&duplex->end_at, load(&duplex->play_written));
}

void
stackchan_duplex_flush(stackchan_duplex_t *duplex)
{
  publish(&duplex->flush_to, load(&duplex->play_written));
  __atomic_fetch_add(&duplex->flushes, 1, __ATOMIC_RELEASE);
}

void
stackchan_duplex_set_gain(stackchan_duplex_t *duplex, int32_t gain)
{
  if (gain < 0) gain = 0;
  if (gain > STACKCHAN_DUPLEX_GAIN_UNITY) gain = STACKCHAN_DUPLEX_GAIN_UNITY;
  __atomic_store_n(&duplex->gain, gain, __ATOMIC_RELAXED);
}

bool
stackchan_duplex_drained(const stackchan_duplex_t *duplex)
{
  const uint32_t sent = load(&duplex->sent);
  if (load(&duplex->play_written) != load(&duplex->play_read)) return false;
  return (int32_t)(sent - load(&duplex->busy_until)) >= 0;
}

int
stackchan_duplex_level(const stackchan_duplex_t *duplex)
{
  return __atomic_load_n(&duplex->level_now, __ATOMIC_ACQUIRE);
}

static uint32_t
heard_until(const stackchan_duplex_t *duplex)
{
  const uint32_t mic = load(&duplex->mic_head);
  const uint32_t ref = load(&duplex->ref_head);
  return (int32_t)(ref - mic) < 0 ? ref : mic;
}

size_t
stackchan_duplex_ready(const stackchan_duplex_t *duplex)
{
  const int32_t ready = (int32_t)(heard_until(duplex) - duplex->ear_at);
  return ready > 0 ? (size_t)ready : 0;
}

static bool
still_there(const stackchan_duplex_t *duplex, uint32_t at)
{
  return (int32_t)(__atomic_load_n(&duplex->mic_claim, __ATOMIC_RELAXED) - at) <= RING
      && (int32_t)(__atomic_load_n(&duplex->ref_claim, __ATOMIC_RELAXED) - at) <= RING;
}

size_t
stackchan_duplex_read(stackchan_duplex_t *duplex, int16_t *mic, int16_t *ref, size_t frames)
{
  if (!frames || frames > STACKCHAN_DUPLEX_READ_MOST) return 0;
  for (int attempt = 0; attempt < READ_TRIES; attempt++) {
    if (stackchan_duplex_ready(duplex) < frames) return 0;
    const uint32_t at = duplex->ear_at;
    ring_get(duplex->mic, at, mic, frames);
    ring_get(duplex->ref, at, ref, frames);
    __atomic_thread_fence(__ATOMIC_ACQUIRE);
    if (still_there(duplex, at)) {
      publish(&duplex->ear_at, at + (uint32_t)frames);
      return frames;
    }
    const uint32_t newer = heard_until(duplex) - STACKCHAN_DUPLEX_READ_MOST;
    if ((int32_t)(newer - at) <= 0) return 0;
    count(&duplex->ear_drop, newer - at);
    publish(&duplex->ear_at, newer);
  }
  return 0;
}

void
stackchan_duplex_counts(const stackchan_duplex_t *duplex, stackchan_duplex_counts_t *counts)
{
  counts->skip = load(&duplex->skip);
  counts->resync = load(&duplex->resync);
  counts->starved = load(&duplex->starved);
  counts->ear_drop = load(&duplex->ear_drop);
}

void
stackchan_resample_init(stackchan_resampler_t *resampler, stackchan_resample_kind_t kind)
{
  memset(resampler, 0, sizeof *resampler);
  resampler->up = resampler->down = 1;
  switch (kind) {
  case STACKCHAN_RESAMPLE_24K_TO_48K:
    resampler->taps = up2_taps;
    resampler->count = sizeof up2_taps / sizeof *up2_taps / 2;
    resampler->up = 2;
    break;
  case STACKCHAN_RESAMPLE_8K_TO_48K:
    resampler->taps = up6_taps;
    resampler->count = sizeof up6_taps / sizeof *up6_taps / 6;
    resampler->up = 6;
    break;
  case STACKCHAN_RESAMPLE_48K_TO_16K:
    resampler->taps = down3_taps;
    resampler->count = sizeof down3_taps / sizeof *down3_taps;
    resampler->down = 3;
    break;
  case STACKCHAN_RESAMPLE_16K_TO_8K:
    resampler->taps = down2_taps;
    resampler->count = sizeof down2_taps / sizeof *down2_taps;
    resampler->down = 2;
    break;
  case STACKCHAN_RESAMPLE_16K_TO_48K:
    resampler->taps = up3_taps;
    resampler->count = sizeof up3_taps / sizeof *up3_taps / 3;
    resampler->up = 3;
    break;
  }
}

static int16_t
filtered(const int16_t *taps, const int16_t *newest, int count)
{
  int32_t sum = 1 << (TAP_BITS - 1);
  for (int tap = 0; tap < count; tap++) sum += (int32_t)*taps++ * *newest--;
  sum >>= TAP_BITS;
  if (sum > 32767) return 32767;
  if (sum < -32768) return -32768;
  return (int16_t)sum;
}

size_t
stackchan_resample(stackchan_resampler_t *resampler, const int16_t *in, size_t count, int16_t *out)
{
  const int taps = resampler->count, up = resampler->up, down = resampler->down;
  int phase = resampler->phase;
  uint32_t at = resampler->at;
  size_t made = 0;
  for (size_t i = 0; i < count; i++) {
    const uint32_t slot = at++ % HISTORY;
    resampler->history[slot] = resampler->history[slot + HISTORY] = in[i];
    if (++phase < down) continue;
    phase = 0;
    const int16_t *newest = resampler->history + slot + HISTORY;
    for (int branch = 0; branch < up; branch++) out[made++] = filtered(resampler->taps + branch * taps, newest, taps);
  }
  resampler->phase = phase;
  resampler->at = at;
  return made;
}
