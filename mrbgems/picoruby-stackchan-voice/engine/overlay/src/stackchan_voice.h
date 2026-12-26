#ifndef STACKCHAN_VOICE_H
#define STACKCHAN_VOICE_H
#include <stdbool.h>

enum {
  STACKCHAN_VOICE_IDLE = 0,
  STACKCHAN_VOICE_WORKING = 1,
  STACKCHAN_VOICE_DONE = 2,
  STACKCHAN_VOICE_UNREAD = 3,
  STACKCHAN_VOICE_FAILED = 4
};

#ifdef __cplusplus
extern "C" {
#endif
bool stackchan_voice_start(const char *text, int permille);
int stackchan_voice_state(void);
const char *stackchan_voice_report(void);
#ifdef __cplusplus
}
#endif
#endif
