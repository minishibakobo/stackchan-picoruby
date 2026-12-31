#ifndef STACKCHAN_LIVE_H
#define STACKCHAN_LIVE_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#define STACKCHAN_LIVE_SOUND   1
#define STACKCHAN_LIVE_PICTURE 2

#define STACKCHAN_LIVE_IN_USE  1
#define STACKCHAN_LIVE_BROKEN  2

#define STACKCHAN_LIVE_PSM           0xD1
#define STACKCHAN_LIVE_SDU_BYTES     480
#define STACKCHAN_LIVE_HEARD_BYTES   128
#define STACKCHAN_LIVE_PICTURE_BYTES 16368
#define STACKCHAN_LIVE_SOUND_BYTES   440

#ifdef __cplusplus
extern "C" {
#endif
bool stackchan_live_start(int quality);
void stackchan_live_stop(void);
bool stackchan_live_wants(int kind);
int stackchan_live_quality(void);
uint8_t *stackchan_live_take(int kind);
void stackchan_live_give(int kind, uint8_t *body, size_t size, uint32_t time_ms);
void stackchan_live_hear(const uint8_t *block, size_t size, uint32_t time_ms);
void stackchan_live_refuse_sound(int reason);
const char *stackchan_live_report(void);
#ifdef __cplusplus
}
#endif
#endif
