#ifndef STACKCHAN_ADPCM_H
#define STACKCHAN_ADPCM_H
#include <stdint.h>

typedef struct {
  int predicted, step_index;
} stackchan_adpcm_t;

#ifdef __cplusplus
extern "C" {
#endif
int16_t stackchan_adpcm_decode(stackchan_adpcm_t *adpcm, int code);
int stackchan_adpcm_encode(stackchan_adpcm_t *adpcm, int sample);
#ifdef __cplusplus
}
#endif
#endif
