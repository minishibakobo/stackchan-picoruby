#ifndef STACKCHAN_CALL_H
#define STACKCHAN_CALL_H
#include <stdbool.h>

bool stackchan_call_start(void);
void stackchan_call_hang_up(void);
bool stackchan_call_is_on(void);

#endif
