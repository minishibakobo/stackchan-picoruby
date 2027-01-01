#ifndef STACKCHAN_CALL_PORT_H
#define STACKCHAN_CALL_PORT_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#define STACKCHAN_CALL_RATE 16000

typedef enum {
  STACKCHAN_CALL_NOTHING,
  STACKCHAN_CALL_LIVE,
  STACKCHAN_CALL_ENDED,
} stackchan_call_event_t;

bool stackchan_call_port_ready(void);
void stackchan_call_port_begin(void);
void stackchan_call_port_end(void);
stackchan_call_event_t stackchan_call_port_event(void);
size_t stackchan_call_port_read(int16_t *samples, size_t room, bool *flushed);
void stackchan_call_port_send(const int16_t *samples, size_t count);

#endif
