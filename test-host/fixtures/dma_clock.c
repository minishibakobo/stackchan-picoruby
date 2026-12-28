#include <stdio.h>

#include "../../mrbgems/picoruby-stackchan-sound/include/stackchan_dma_clock.h"

int
main(void)
{
  static const char buffers[STACKCHAN_DMA_CLOCK_BUFFERS];
  stackchan_dma_clock_t clock = { 0 };
  int buffer, us;
  while (scanf("%d %d", &buffer, &us) == 2)
    printf("%u\n", stackchan_dma_clock_elapsed(&clock, &buffers[buffer % STACKCHAN_DMA_CLOCK_BUFFERS], us, 5000));
  return 0;
}
