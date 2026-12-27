#ifndef STACKCHAN_DESK_H
#define STACKCHAN_DESK_H
#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif
void stackchan_desk_open(void *desk);
void stackchan_desk_close(int raised);
int stackchan_desk_raised(void);

void stackchan_desk_take(void *buffer, int at, int bytes, int from);
void stackchan_desk_give(void *buffer, int at, int bytes, int to);

void stackchan_desk_port_lock(void);
void stackchan_desk_port_unlock(void);
#ifdef __cplusplus
}
#endif
#endif
