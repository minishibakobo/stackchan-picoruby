#ifndef STACKCHAN_TASKS_H
#define STACKCHAN_TASKS_H
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif
bool stackchan_tasks_start_ear(bool (*step)(void));
bool stackchan_tasks_wake_ear_from_isr(void);
int stackchan_tasks_ear_stack_free(void);
#ifdef __cplusplus
}
#endif
#endif
