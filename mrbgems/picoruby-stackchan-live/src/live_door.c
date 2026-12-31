#include "../include/live_door.h"

#define NUMBERS   1000000
#define KEY_BYTES 16

#define GET(shared)        __atomic_load_n(&(shared), __ATOMIC_SEQ_CST)
#define SET(shared, value) __atomic_store_n(&(shared), (value), __ATOMIC_SEQ_CST)

static bool is_open;
static int asked, number = LIVE_DOOR_NO_NUMBER;

void
live_door_open(void)
{
  if (GET(is_open)) return;
  SET(asked, 0);
  SET(number, LIVE_DOOR_NO_NUMBER);
  SET(is_open, true);
}

void
live_door_shut(void)
{
  SET(is_open, false);
  SET(number, LIVE_DOOR_NO_NUMBER);
}

bool
live_door_is_open(void)
{
  return GET(is_open);
}

live_door_t
live_door_knock(bool encrypted, bool authenticated, int key_bytes)
{
  if (!GET(is_open)) return LIVE_DOOR_SHUT;
  if (encrypted && authenticated && key_bytes == KEY_BYTES) return LIVE_DOOR_IN;
  return GET(asked) < LIVE_DOOR_TRIES ? LIVE_DOOR_ASK : LIVE_DOOR_SHUT;
}

uint32_t
live_door_ask(uint32_t random)
{
  const uint32_t made = random % NUMBERS;
  if (!GET(is_open) || GET(asked) >= LIVE_DOOR_TRIES) return made;
  SET(asked, GET(asked) + 1);
  SET(number, (int)made);
  if (!GET(is_open)) SET(number, LIVE_DOOR_NO_NUMBER);
  return made;
}

void
live_door_answered(void)
{
  SET(number, LIVE_DOOR_NO_NUMBER);
}

int
live_door_number(void)
{
  return GET(number);
}

int
live_door_asked(void)
{
  return GET(asked);
}
