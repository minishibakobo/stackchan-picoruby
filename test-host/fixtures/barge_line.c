#include <stdio.h>

#include "../../mrbgems/picoruby-stackchan-sound/include/stackchan_barge.h"

int
main(void)
{
  stackchan_barge_t barge;
  int cleaned, reference, sounding;
  stackchan_barge_init(&barge);
  while (scanf("%d %d %d", &cleaned, &reference, &sounding) == 3)
    printf("%d\n", stackchan_barge_feed(&barge, cleaned, reference, sounding));
  return 0;
}
