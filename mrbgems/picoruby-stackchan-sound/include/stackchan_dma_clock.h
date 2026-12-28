#ifndef STACKCHAN_DMA_CLOCK_H
#define STACKCHAN_DMA_CLOCK_H
#include <stdint.h>

#define STACKCHAN_DMA_CLOCK_BUFFERS 6

typedef struct {
  const void *buffers[STACKCHAN_DMA_CLOCK_BUFFERS];
  int known, last;
  int64_t last_us;
} stackchan_dma_clock_t;

static inline uint32_t
stackchan_dma_clock_elapsed(stackchan_dma_clock_t *clock, const void *buffer, int64_t now_us, int block_us)
{
  int index = 0;
  while (index < clock->known && clock->buffers[index] != buffer) index++;
  const int passed = (int)((now_us - clock->last_us + block_us / 2) / block_us);
  const int first = clock->known == 0;
  int blocks = 1;
  if (!first && clock->known < STACKCHAN_DMA_CLOCK_BUFFERS && passed > 1) {
    clock->known = 0;
    index = 0;
    blocks = passed;
  }
  if (index == clock->known && clock->known < STACKCHAN_DMA_CLOCK_BUFFERS) {
    clock->buffers[clock->known++] = buffer;
  } else if (clock->known == STACKCHAN_DMA_CLOCK_BUFFERS) {
    blocks = (index - clock->last + STACKCHAN_DMA_CLOCK_BUFFERS - 1) % STACKCHAN_DMA_CLOCK_BUFFERS + 1;
    while (passed - blocks > STACKCHAN_DMA_CLOCK_BUFFERS / 2) blocks += STACKCHAN_DMA_CLOCK_BUFFERS;
  }
  clock->last = index;
  clock->last_us = now_us;
  return first ? 1 : (uint32_t)blocks;
}

#endif
