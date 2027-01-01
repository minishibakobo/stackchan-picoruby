#ifndef STACKCHAN_EAR_H
#define STACKCHAN_EAR_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#define STACKCHAN_EAR_LINE_FRAMES   1536
#define STACKCHAN_EAR_FRAMES        512
#define STACKCHAN_EAR_BLOCK_SAMPLES 256
#define STACKCHAN_EAR_LONGEST_DELAY 1023

typedef void (*stackchan_ear_listener_t)(const int16_t *samples, size_t count);

#ifdef __cplusplus
extern "C" {
#endif
bool stackchan_ear_start(void);
void stackchan_ear_stop(void);
bool stackchan_ear_listening(void);
void stackchan_ear_chunk(const int16_t *mic, const int16_t *reference);
void stackchan_ear_send_to(stackchan_ear_listener_t listener);
size_t stackchan_ear_read(uint8_t *out, size_t room);
bool stackchan_ear_set(const char *name, int value);
bool stackchan_ear_record(int samples);
size_t stackchan_ear_tape(size_t at, uint8_t *out, size_t room);
bool stackchan_ear_probe(void);
const char *stackchan_ear_report(void);
#ifdef __cplusplus
}
#endif
#endif
