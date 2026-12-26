#ifndef STACKCHAN_EAR_H
#define STACKCHAN_EAR_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#define STACKCHAN_EAR_LINE_FRAMES   1536
#define STACKCHAN_EAR_FRAMES        512
#define STACKCHAN_EAR_RATE          16000
#define STACKCHAN_EAR_BLOCK_SAMPLES 256
#define STACKCHAN_EAR_BLOCK_BYTES   132
#define STACKCHAN_EAR_BLOCKS        248
#define STACKCHAN_EAR_TAPE_SAMPLES  64000
#define STACKCHAN_EAR_LONGEST_DELAY 1023

#define STACKCHAN_EAR_SPEECH   1
#define STACKCHAN_EAR_SOUNDING 2
#define STACKCHAN_EAR_GAP      4

#ifdef __cplusplus
extern "C" {
#endif
bool stackchan_ear_open(void);
bool stackchan_ear_start(void);
void stackchan_ear_stop(void);
bool stackchan_ear_listening(void);
void stackchan_ear_chunk(const int16_t *mic, const int16_t *reference);
size_t stackchan_ear_read(uint8_t *out, size_t room);
bool stackchan_ear_set(const char *name, int value);
bool stackchan_ear_record(int samples);
size_t stackchan_ear_tape(size_t at, const uint8_t **part, size_t room);
bool stackchan_ear_probe(void);
const char *stackchan_ear_report(void);
#ifdef __cplusplus
}
#endif
#endif
