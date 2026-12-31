#include <stdio.h>
#include <string.h>

#include "live_chunk.h"
#include "multicore_task.h"
#include "spinel_mrbgem/stackchan_logic.h"
#include "stackchan_desk.h"

#include "../include/stackchan_live.h"
#include "../include/stackchan_live_port.h"

#define PICTURE_SLOTS 3
#define SOUND_SLOTS   16
#define PICTURE_ROOM  (LIVE_CHUNK_HEAD_BYTES + STACKCHAN_LIVE_PICTURE_BYTES)
#define SOUND_ROOM    (LIVE_CHUNK_HEAD_BYTES + STACKCHAN_LIVE_SOUND_BYTES)
#define PICTURES      (PICTURE_SLOTS * PICTURE_ROOM)
#define SHELVES       (PICTURES + SOUND_SLOTS * SOUND_ROOM)
#define STACK_BYTES   8192
#define BUSY_MS       10

static uint8_t *shelves;
static multicore_task_t task;

static size_t
room_of(int kind)
{
  return kind == LIVE_CHUNK_SOUND ? SOUND_ROOM : PICTURE_ROOM;
}

static uint8_t *
shelf_of(int kind)
{
  return shelves + (kind == LIVE_CHUNK_SOUND ? PICTURES : 0);
}

static void
wake(void)
{
  MULTICORE_task_wake(&task);
}

static bool
send_a_part(int link, int room)
{
  intptr_t kind = 0, slot = 0, at = 0, count = 0;
  STACKCHAN_ASK(NULL, live_turn(room, &kind));
  if (kind == 0) return false;
  STACKCHAN_ASK(NULL, live_sending(&slot));
  STACKCHAN_ASK(NULL, live_at(&at));
  STACKCHAN_ASK(NULL, live_count(&count));
  if (!stackchan_live_port_send(link, (uint8_t)kind, shelf_of((int)kind) + slot * room_of((int)kind) + at, (size_t)count)) return false;
  STACKCHAN_ASK(NULL, live_sent());
  return true;
}

static int32_t
step(void *context)
{
  bool wipe = false, waiting = false;
  (void)context;
  STACKCHAN_ASK(NULL, live_wipe(&wipe));
  if (wipe) {
    stackchan_live_port_close();
    memset(shelves, 0, SHELVES);
  }
  const int link = stackchan_live_port_link();
  STACKCHAN_ASK(NULL, live_linked(link));
  const int room = stackchan_live_port_room();
  if (room > 0 && send_a_part(link, room)) return 0;
  STACKCHAN_ASK(NULL, live_waiting(&waiting));
  return waiting ? BUSY_MS : MULTICORE_TASK_UNTIL_WOKEN;
}

bool
stackchan_live_start(int quality)
{
  static const multicore_task_config_t config = {
    .name = "live", .step = step, .core = 1, .priority = 1, .stack_bytes = STACK_BYTES, .stack_in_psram = true,
  };
  if (!shelves) shelves = stackchan_live_port_alloc(SHELVES);
  if (!shelves || !stackchan_live_port_open(STACKCHAN_LIVE_PSM, wake) || MULTICORE_task_start(&task, &config) != 0) return false;
  STACKCHAN_ASK(NULL, live_open(quality));
  wake();
  return true;
}

void
stackchan_live_stop(void)
{
  STACKCHAN_ASK(NULL, live_close());
  wake();
}

bool
stackchan_live_wants(int kind)
{
  bool wanted = false;
  STACKCHAN_ASK(NULL, live_wants(kind, &wanted));
  return wanted;
}

int
stackchan_live_quality(void)
{
  intptr_t quality = 0;
  STACKCHAN_ASK(NULL, live_quality(&quality));
  return (int)quality;
}

uint8_t *
stackchan_live_take(int kind)
{
  intptr_t slot = -1;
  STACKCHAN_ASK(NULL, live_slot(kind, &slot));
  return slot < 0 ? NULL : shelf_of(kind) + slot * room_of(kind) + LIVE_CHUNK_HEAD_BYTES;
}

void
stackchan_live_give(int kind, uint8_t *body, size_t size, uint32_t time_ms)
{
  const size_t room = room_of(kind);
  const intptr_t slot = (body - shelf_of(kind)) / (intptr_t)room;
  const size_t kept = size <= room - LIVE_CHUNK_HEAD_BYTES ? size : 0;
  intptr_t number = 0;
  bool taken = false;
  STACKCHAN_ASK(NULL, live_number(kind, &number));
  const live_chunk_t chunk = {.kind = (uint8_t)kind, .number = (uint32_t)number, .time_ms = time_ms, .size = (uint32_t)kept};
  live_chunk_write(body - LIVE_CHUNK_HEAD_BYTES, &chunk);
  STACKCHAN_ASK(NULL, live_fill(kind, slot, kept ? LIVE_CHUNK_HEAD_BYTES + kept : 0, &taken));
  if (!taken) memset(body, 0, room - LIVE_CHUNK_HEAD_BYTES);
  wake();
}

const char *
stackchan_live_report(void)
{
  static char line[256];
  const char *report = "";
  size_t length = 0;
  stackchan_desk_open(NULL);
  const int raised = stackchan_logic_StackchanLogic_live_report(&report, &length);
  snprintf(line, sizeof line, "%.*s,stack_free:%d", (int)length, report, MULTICORE_task_stack_free(&task));
  stackchan_desk_close(raised);
  return line;
}

#if defined(PICORB_VM_MRUBY)
#include "mruby/stackchan_live.c"
#endif
