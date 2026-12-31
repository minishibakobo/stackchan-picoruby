#ifndef STACKCHAN_LIVE_PORT_H
#define STACKCHAN_LIVE_PORT_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#define STACKCHAN_LIVE_PACKETS_AHEAD 2
#define STACKCHAN_LIVE_ACL_BYTES     251

#ifdef __cplusplus
extern "C" {
#endif
bool stackchan_live_port_open(int psm, void (*wake)(void));
void stackchan_live_port_watch_door(void);
void stackchan_live_port_close(void);
int stackchan_live_port_link(void);
bool stackchan_live_port_ready(void);
bool stackchan_live_port_send(int link, const uint8_t *head, size_t head_count, const uint8_t *bytes, size_t count);
size_t stackchan_live_port_hear(int link, uint8_t *to);
void *stackchan_live_port_alloc(size_t bytes);
#ifdef __cplusplus
}
#endif
#endif
