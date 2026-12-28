#ifndef STACKCHAN_STREAM_H
#define STACKCHAN_STREAM_H
#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif
bool stackchan_stream_open(void);
int stackchan_stream_push(const uint8_t *adpcm, int bytes);
bool stackchan_stream_finish(void);
bool stackchan_stream_stop(void);
bool stackchan_stream_playing(void);
const char *stackchan_stream_report(void);

#ifdef __cplusplus
}
#endif
#endif
