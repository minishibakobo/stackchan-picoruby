#include <stdio.h>
#include <string.h>

#include "multicore_task.h"
#include "spinel_mrbgem/stackchan_logic.h"
#include "live_chunk.h"
#include "stackchan_desk.h"
#include "stackchan_live.h"

#include "../include/stackchan_camera.h"
#include "../include/stackchan_camera_port.h"

#define CELL       (STACKCHAN_CAMERA_WIDTH / STACKCHAN_CAMERA_THUMB_WIDTH)
#define BAND_BYTES (STACKCHAN_CAMERA_WIDTH * 2 * CELL)
#define STACK_BYTES 16384
#define THUMBS     (2 * STACKCHAN_CAMERA_THUMB_BYTES)

enum { REST, CLOSE, BRING_UP, LOOK };

static uint8_t *thumbs, *jpeg, *half;
static multicore_task_t task;

static int
ms_since(int64_t us)
{
  return (int)((stackchan_camera_port_now_us() - us) / 1000);
}

static void
close_camera(void)
{
  bool up = false;
  STACKCHAN_ASK(NULL, camera_up(&up));
  if (up) stackchan_camera_port_deinit();
  memset(thumbs, 0, THUMBS);
  memset(jpeg, 0, STACKCHAN_CAMERA_JPEG_BYTES);
  if (half) memset(half, 0, STACKCHAN_CAMERA_LIVE_BYTES);
  STACKCHAN_ASK(NULL, camera_closed());
}

static void
bring_up(void)
{
  const int64_t from = stackchan_camera_port_now_us();
  const char *failure = stackchan_camera_port_init();
  const int ms = ms_since(from);
  if (!failure) failure = "";
  STACKCHAN_ASK(NULL, camera_brought_up(failure, strlen(failure), ms));
}

static void
shrink(const uint8_t *yuv)
{
  intptr_t slot = 0;
  STACKCHAN_ASK(NULL, camera_slot(&slot));
  uint8_t *line = thumbs + slot * STACKCHAN_CAMERA_THUMB_BYTES;
  for (int row = 0; row < STACKCHAN_CAMERA_THUMB_HEIGHT; row++) {
    STACKCHAN_ASK((void *)(yuv + row * BAND_BYTES), camera_shrink());
    STACKCHAN_ASK(line + row * STACKCHAN_CAMERA_THUMB_WIDTH, camera_line());
  }
}

static void
develop(const stackchan_camera_frame_t *frame, int quality)
{
  const int64_t from = stackchan_camera_port_now_us();
  const size_t size = stackchan_camera_port_encode(frame, quality, jpeg, STACKCHAN_CAMERA_JPEG_BYTES);
  bool kept = true;
  STACKCHAN_ASK(NULL, camera_developed(size, ms_since(from), &kept));
  if (!kept) memset(jpeg, 0, STACKCHAN_CAMERA_JPEG_BYTES);
}

static void
show_live(const uint8_t *yuv, int64_t from)
{
  if (!stackchan_live_wants(LIVE_CHUNK_PICTURE)) return;
  if (!half) half = stackchan_camera_port_alloc(STACKCHAN_CAMERA_LIVE_BYTES);
  uint8_t *picture = half ? stackchan_live_take(LIVE_CHUNK_PICTURE) : NULL;
  if (!picture) return;
  for (int row = 0; row < STACKCHAN_CAMERA_LIVE_HEIGHT; row++) {
    STACKCHAN_ASK((void *)(yuv + row * STACKCHAN_CAMERA_WIDTH * 4), camera_halve());
    STACKCHAN_ASK(half + row * STACKCHAN_CAMERA_LIVE_WIDTH * 2, camera_half_line());
  }
  const size_t size = stackchan_camera_port_encode_live(half, stackchan_live_quality(), picture, STACKCHAN_LIVE_PICTURE_BYTES);
  stackchan_live_give(LIVE_CHUNK_PICTURE, picture, size, (uint32_t)(from / 1000));
}

static void
look(void)
{
  const int64_t from = stackchan_camera_port_now_us();
  stackchan_camera_frame_t frame;
  const bool taken = stackchan_camera_port_take(&frame);
  if (!taken || frame.size < STACKCHAN_CAMERA_FRAME_BYTES) {
    if (taken) stackchan_camera_port_return(&frame);
    STACKCHAN_ASK(NULL, camera_dropped());
    return;
  }
  intptr_t quality = -1;
  shrink(frame.data);
  STACKCHAN_ASK(NULL, camera_seen(ms_since(from), &quality));
  if (quality >= 0) develop(&frame, (int)quality);
  show_live(frame.data, from);
  stackchan_camera_port_return(&frame);
}

static int32_t
step(void *context)
{
  (void)context;
  intptr_t next = REST, interval = STACKCHAN_CAMERA_INTERVAL_MS;
  STACKCHAN_ASK(NULL, camera_step(&next));
  if (next == CLOSE) close_camera();
  if (next == BRING_UP) bring_up();
  if (next == REST) return STACKCHAN_CAMERA_IDLE_MS;
  if (next != LOOK) return 0;
  look();
  STACKCHAN_ASK(NULL, camera_rested(MULTICORE_task_stack_free(&task)));
  STACKCHAN_ASK(NULL, camera_interval(&interval));
  return (int32_t)interval;
}

static bool
refuse(const char *why)
{
  STACKCHAN_ASK(NULL, camera_refuse(why, strlen(why)));
  return false;
}

bool
stackchan_camera_start(int interval_ms)
{
  static const multicore_task_config_t config = {
    .name = "camera", .step = step, .core = 1, .priority = 1, .stack_bytes = STACK_BYTES, .stack_in_psram = true,
  };
  bool needed = false;
  STACKCHAN_ASK(NULL, camera_needs_start(interval_ms, &needed));
  if (!needed) return true;
  if (!thumbs) thumbs = stackchan_camera_port_alloc(THUMBS);
  if (!jpeg) jpeg = stackchan_camera_port_alloc(STACKCHAN_CAMERA_JPEG_BYTES);
  if (!thumbs || !jpeg) return refuse("memory");
  if (MULTICORE_task_start(&task, &config) != 0) return refuse("task");
  STACKCHAN_ASK(NULL, camera_start());
  return true;
}

void
stackchan_camera_stop(void)
{
  STACKCHAN_ASK(NULL, camera_stop());
}

stackchan_camera_state_t
stackchan_camera_state(void)
{
  intptr_t state = STACKCHAN_CAMERA_FAILED;
  STACKCHAN_ASK(NULL, camera_state(&state));
  return (stackchan_camera_state_t)state;
}

const char *
stackchan_camera_state_name(void)
{
  static const char *const names[] = { "off", "starting", "on", "shooting", "stopping", "failed" };
  return names[stackchan_camera_state()];
}

const uint8_t *
stackchan_camera_thumbnail(void)
{
  intptr_t slot = -1;
  STACKCHAN_ASK(NULL, camera_thumbnail(&slot));
  return slot < 0 ? NULL : thumbs + slot * STACKCHAN_CAMERA_THUMB_BYTES;
}

bool
stackchan_camera_shoot(int quality)
{
  bool asked = false;
  STACKCHAN_ASK(NULL, camera_shoot(quality, &asked));
  return asked;
}

size_t
stackchan_camera_jpeg_size(void)
{
  intptr_t size = 0;
  STACKCHAN_ASK(NULL, camera_jpeg_size(&size));
  return size;
}

size_t
stackchan_camera_jpeg_part(size_t at, size_t size, const uint8_t **part)
{
  const size_t whole = stackchan_camera_jpeg_size();
  if (at >= whole) return 0;
  *part = jpeg + at;
  return size < whole - at ? size : whole - at;
}

const char *
stackchan_camera_report(void)
{
  static char line[256];
  int internal_free, internal_least;
  const char *report = "";
  size_t length = 0;
  stackchan_camera_port_memory(&internal_free, &internal_least);
  stackchan_desk_open(NULL);
  const int raised = stackchan_logic_StackchanLogic_camera_report(internal_free, internal_least, &report, &length);
  snprintf(line, sizeof line, "%.*s", (int)length, report);
  stackchan_desk_close(raised);
  return line;
}

#if defined(PICORB_VM_MRUBY)
#include "mruby/stackchan_camera.c"
#endif
