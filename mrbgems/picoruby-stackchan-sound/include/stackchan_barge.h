#ifndef STACKCHAN_BARGE_H
#define STACKCHAN_BARGE_H
#include <stdbool.h>
#include <stdint.h>

typedef enum {
  STACKCHAN_BARGE_NOTHING,
  STACKCHAN_BARGE_DUCK,
  STACKCHAN_BARGE_RELEASE,
  STACKCHAN_BARGE_CUT
} stackchan_barge_action_t;

typedef struct {
  int over_noise;
  int over_echo;
  int leak;
  int noise;
  int echo;
  uint32_t votes;
  bool ducked, speech;
} stackchan_barge_t;

#ifdef __cplusplus
extern "C" {
#endif
void stackchan_barge_init(stackchan_barge_t *barge);
void stackchan_barge_rest(stackchan_barge_t *barge);
stackchan_barge_action_t stackchan_barge_feed(stackchan_barge_t *barge, int cleaned, int reference, bool sounding);
#ifdef __cplusplus
}
#endif
#endif
