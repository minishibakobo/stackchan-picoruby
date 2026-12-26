#include "../include/stackchan_adpcm.h"

static const int16_t steps[89] = {
  7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31, 34, 37, 41, 45, 50, 55, 60, 66, 73, 80, 88, 97, 107, 118,
  130, 143, 157, 173, 190, 209, 230, 253, 279, 307, 337, 371, 408, 449, 494, 544, 598, 658, 724, 796, 876, 963, 1060,
  1166, 1282, 1411, 1552, 1707, 1878, 2066, 2272, 2499, 2749, 3024, 3327, 3660, 4026, 4428, 4871, 5358, 5894, 6484, 7132,
  7845, 8630, 9493, 10442, 11487, 12635, 13899, 15289, 16818, 18500, 20350, 22385, 24623, 27086, 29794, 32767
};
static const int8_t step_moves[8] = { -1, -1, -1, -1, 2, 4, 6, 8 };

int16_t
stackchan_adpcm_decode(stackchan_adpcm_t *adpcm, int code)
{
  const int step = steps[adpcm->step_index];
  int change = step >> 3;
  if (code & 4) change += step;
  if (code & 2) change += step >> 1;
  if (code & 1) change += step >> 2;
  adpcm->predicted += code & 8 ? -change : change;
  if (adpcm->predicted > 32767) adpcm->predicted = 32767;
  if (adpcm->predicted < -32768) adpcm->predicted = -32768;
  adpcm->step_index += step_moves[code & 7];
  if (adpcm->step_index < 0) adpcm->step_index = 0;
  if (adpcm->step_index > 88) adpcm->step_index = 88;
  return (int16_t)adpcm->predicted;
}

int
stackchan_adpcm_encode(stackchan_adpcm_t *adpcm, int sample)
{
  const int step = steps[adpcm->step_index];
  int diff = sample - adpcm->predicted;
  int code = 0;
  if (diff < 0) {
    code = 8;
    diff = -diff;
  }
  if (diff >= step) {
    code |= 4;
    diff -= step;
  }
  if (diff >= step >> 1) {
    code |= 2;
    diff -= step >> 1;
  }
  if (diff >= step >> 2) code |= 1;
  stackchan_adpcm_decode(adpcm, code);
  return code;
}
