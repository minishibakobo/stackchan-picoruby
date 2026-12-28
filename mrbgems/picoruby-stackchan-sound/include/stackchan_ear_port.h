#ifndef STACKCHAN_EAR_PORT_H
#define STACKCHAN_EAR_PORT_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif
void *stackchan_ear_port_alloc(size_t bytes, bool internal);
bool stackchan_ear_port_sounding(void);
int stackchan_ear_port_waited_ms(void);
void stackchan_ear_port_rank(int rank);
void stackchan_ear_port_duck(int on);
void stackchan_ear_port_cut(void);
void stackchan_ear_port_sleep_ms(int ms);
int64_t stackchan_ear_port_now_us(void);
void stackchan_ear_port_line(char *out, size_t room);
#ifdef __cplusplus
}
#endif
#endif
