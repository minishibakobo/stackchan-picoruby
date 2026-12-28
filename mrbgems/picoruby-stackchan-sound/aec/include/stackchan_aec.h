#ifndef STACKCHAN_AEC_H
#define STACKCHAN_AEC_H

#include <stdbool.h>
#include <stdint.h>

#define STACKCHAN_AEC_FRAMES 512

bool stackchan_aec_open(int level, int filter_length);
void stackchan_aec_run(int16_t *mic, int16_t *reference, int16_t *cleaned);
void stackchan_aec_close(void);
const char *stackchan_aec_rehearse(void);

#endif
