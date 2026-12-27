#include <string.h>

#include "spinel_mrbgem/stackchan_logic.h"

#include "../include/stackchan_desk.h"

static uint8_t *desk;
static int raises;

void
stackchan_desk_open(void *on_the_desk)
{
  stackchan_desk_port_lock();
  stackchan_logic_init();
  desk = on_the_desk;
}

void
stackchan_desk_close(int raised)
{
  desk = NULL;
  if (raised) raises++;
  stackchan_desk_port_unlock();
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
