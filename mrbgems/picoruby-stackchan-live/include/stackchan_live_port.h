#ifndef STACKCHAN_LIVE_PORT_H
#define STACKCHAN_LIVE_PORT_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif
bool stackchan_live_port_open(int psm, void (*wake)(void));
void stackchan_live_port_close(void);
int stackchan_live_port_link(void);
int stackchan_live_port_room(void);
bool stackchan_live_port_send(int link, uint8_t kind, const uint8_t *bytes, size_t count);
void *stackchan_live_port_alloc(size_t bytes);
#ifdef __cplusplus
}
#endif
#endif
