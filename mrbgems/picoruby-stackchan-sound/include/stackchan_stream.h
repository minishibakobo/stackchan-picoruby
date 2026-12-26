#ifndef STACKCHAN_STREAM_H
#define STACKCHAN_STREAM_H
#include <stdbool.h>
#include <stdint.h>

#define STACKCHAN_STREAM_RING   32768
#define STACKCHAN_STREAM_AHEAD  4096
#define STACKCHAN_STREAM_REFILL 2048
#define STACKCHAN_STREAM_GONE_MS 5000

#ifdef __cplusplus
extern "C" {
#endif
bool stackchan_stream_open(void);
int stackchan_stream_push(const uint8_t *adpcm, int bytes);
bool stackchan_stream_finish(void);
bool stackchan_stream_stop(void);
bool stackchan_stream_playing(void);
const char *stackchan_stream_report(void);
void stackchan_sound_heard(const int16_t *samples, int count);
void stackchan_sound_over(void);
int stackchan_sound_level(void);
#ifdef __cplusplus
}
#endif
#endif
