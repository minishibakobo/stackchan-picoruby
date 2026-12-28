#include <string.h>

#include "multicore_task.h"
#include "spinel_mrbgem/stackchan_logic.h"

#include "../include/stackchan_desk.h"

static multicore_lock_t lock;
static uint8_t *desk;
static int raises;

void
stackchan_desk_open(void *on_the_desk)
{
  MULTICORE_lock(&lock);
  stackchan_logic_init();
  desk = on_the_desk;
}

void
stackchan_desk_close(int raised)
{
  desk = NULL;
  if (raised) raises++;
  MULTICORE_unlock(&lock);
}

int
stackchan_desk_raised(void)
{
  return raises;
}

void
stackchan_desk_take(void *buffer, int at, int bytes, int from)
{
  memcpy((uint8_t *)buffer + at, desk + from, bytes);
}

void
stackchan_desk_give(void *buffer, int at, int bytes, int to)
{
  memcpy(desk + to, (uint8_t *)buffer + at, bytes);
}
