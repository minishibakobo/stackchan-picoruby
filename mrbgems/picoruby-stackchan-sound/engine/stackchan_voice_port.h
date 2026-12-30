#ifndef STACKCHAN_VOICE_PORT_H
#define STACKCHAN_VOICE_PORT_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif
void *stackchan_voice_port_alloc(size_t bytes);
bool stackchan_voice_port_run(void (*job)(void));
bool stackchan_voice_port_write(const int16_t *samples, int count, int rate);
void stackchan_voice_port_finish(void);
bool stackchan_voice_port_was_cut(void);
int stackchan_voice_port_level(void);
int64_t stackchan_voice_port_now_us(void);
void stackchan_voice_port_memory(int *stack_free, int *internal_free, int *internal_least);
#ifdef __cplusplus
}
#endif
#endif
