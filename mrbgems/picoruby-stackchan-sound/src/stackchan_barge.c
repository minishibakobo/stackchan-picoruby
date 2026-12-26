#include "../include/stackchan_barge.h"

#define QUIETEST    20
#define DUCK_WINDOW 5
#define DUCK_VOTES  4
#define CUT_WINDOW  14
#define CUT_VOTES   10

static int
votes(uint32_t bits, int window)
{
  return __builtin_popcount(bits & ((1u << window) - 1));
}

void
stackchan_barge_init(stackchan_barge_t *barge)
{
  *barge = (stackchan_barge_t){ .over_noise = 400, .over_echo = 200, .leak = 100, .noise = QUIETEST };
}

void
stackchan_barge_rest(stackchan_barge_t *barge)
{
  barge->votes = 0;
  barge->echo = 0;
  barge->ducked = barge->speech = false;
}

static void
follow_noise(stackchan_barge_t *barge, int cleaned)
{
  if (cleaned < barge->noise) barge->noise -= (barge->noise - cleaned + 3) / 4;
  else barge->noise += barge->noise / 64 + 1;
  if (barge->noise < QUIETEST) barge->noise = QUIETEST;
}

stackchan_barge_action_t
stackchan_barge_feed(stackchan_barge_t *barge, int cleaned, int reference, bool sounding)
{
  barge->echo = barge->echo * 3 / 4;
  if (reference > barge->echo) barge->echo = reference;
  const int left = barge->echo * barge->leak / 1000;
  barge->speech = cleaned * 100 > barge->noise * barge->over_noise && cleaned * 100 > left * barge->over_echo;
  if (!barge->speech || !sounding) follow_noise(barge, cleaned);
  barge->votes = barge->votes << 1 | barge->speech;
  if (!sounding) {
    const bool was = barge->ducked;
    barge->votes = 0;
    barge->ducked = false;
    return was ? STACKCHAN_BARGE_RELEASE : STACKCHAN_BARGE_NOTHING;
  }
  if (votes(barge->votes, CUT_WINDOW) >= CUT_VOTES) {
    barge->votes = 0;
    barge->ducked = false;
    return STACKCHAN_BARGE_CUT;
  }
  if (!barge->ducked && votes(barge->votes, DUCK_WINDOW) >= DUCK_VOTES) {
    barge->ducked = true;
    return STACKCHAN_BARGE_DUCK;
  }
  if (barge->ducked && votes(barge->votes, DUCK_WINDOW) == 0) {
    barge->ducked = false;
    return STACKCHAN_BARGE_RELEASE;
  }
  return STACKCHAN_BARGE_NOTHING;
}
