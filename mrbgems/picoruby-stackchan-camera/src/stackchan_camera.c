#include <stdio.h>
#include <string.h>

#include "../include/stackchan_camera.h"
#include "../include/stackchan_camera_port.h"

#define get(v)    __atomic_load_n(&(v), __ATOMIC_ACQUIRE)
#define put(v, x) __atomic_store_n(&(v), (x), __ATOMIC_RELEASE)
#define CELL      (STACKCHAN_CAMERA_WIDTH / STACKCHAN_CAMERA_THUMB_WIDTH)
#define THUMBS    (2 * STACKCHAN_CAMERA_THUMB_BYTES)

static bool want_on;
static uint32_t starts, stops, asked, asked_stops;
static int asked_quality;
static int interval = STACKCHAN_CAMERA_INTERVAL_MS;

static bool busy, up;
static uint32_t seen_stops, failed_start, done;
static uint32_t thumb_count, thumb_stops;
static uint32_t photo_size, photo_for, photo_stops;
static const char *error = "none";
static int init_ms, frames, dropped, frame_ms, jpeg_ms, jpeg_bytes, stack_free;

static uint8_t *thumbs, *jpeg;
static bool spawned;

static int
ms_since(int64_t us)
{
  return (int)((stackchan_camera_port_now_us() - us) / 1000);
}

static void
wipe(void)
{
  put(thumb_count, 0);
  put(photo_size, 0);
  memset(thumbs, 0, THUMBS);
  memset(jpeg, 0, STACKCHAN_CAMERA_JPEG_BYTES);
}

static void
shrink(const uint8_t *yuv, uint32_t generation)
{
  const uint32_t count = thumb_count + 1;
  uint8_t *out = thumbs + (count % 2) * STACKCHAN_CAMERA_THUMB_BYTES;
  for (int row = 0; row < STACKCHAN_CAMERA_THUMB_HEIGHT; row++) {
    for (int column = 0; column < STACKCHAN_CAMERA_THUMB_WIDTH; column++) {
      const uint8_t *cell = yuv + (row * CELL * STACKCHAN_CAMERA_WIDTH + column * CELL) * 2;
      uint32_t sum = 0;
      for (int y = 0; y < CELL; y++)
        for (int x = 0; x < CELL; x++) sum += cell[(y * STACKCHAN_CAMERA_WIDTH + x) * 2];
      *out++ = (uint8_t)(sum / (CELL * CELL));
    }
  }
  put(thumb_stops, generation);
  put(thumb_count, count);
}

static void
shot_done(uint32_t shot, uint32_t generation, uint32_t size, const char *outcome)
{
  put(photo_size, size);
  put(photo_for, shot);
  put(photo_stops, generation);
  put(error, outcome);
  put(done, shot);
}

static void
develop(const stackchan_camera_frame_t *frame, uint32_t shot, uint32_t generation)
{
  const int64_t from = stackchan_camera_port_now_us();
  const size_t size = stackchan_camera_port_encode(frame, asked_quality, jpeg, STACKCHAN_CAMERA_JPEG_BYTES);
  if (get(stops) != generation) return;
  jpeg_ms = ms_since(from);
  jpeg_bytes = (int)size;
  if (size > 0 && size <= STACKCHAN_CAMERA_JPEG_BYTES) {
    shot_done(shot, generation, (uint32_t)size, "none");
  } else {
    memset(jpeg, 0, STACKCHAN_CAMERA_JPEG_BYTES);
    shot_done(shot, generation, 0, size ? "jpeg_too_big" : "jpeg");
  }
}

static void
look(uint32_t generation)
{
  const uint32_t shot = get(asked);
  const bool wanted = shot != done && get(asked_stops) == generation;
  const int64_t from = stackchan_camera_port_now_us();
  stackchan_camera_frame_t frame;
  const bool taken = stackchan_camera_port_take(&frame);
  if (!taken || frame.size < STACKCHAN_CAMERA_FRAME_BYTES) {
    if (taken) stackchan_camera_port_return(&frame);
    dropped++;
    if (wanted) shot_done(shot, generation, 0, "frame");
    return;
  }
  shrink(frame.data, generation);
  frame_ms = ms_since(from);
  frames++;
  if (wanted) develop(&frame, shot, generation);
  stackchan_camera_port_return(&frame);
}

static bool
bring_up(uint32_t start)
{
  put(busy, true);
  put(error, "none");
  const int64_t from = stackchan_camera_port_now_us();
  const char *failure = stackchan_camera_port_init();
  init_ms = ms_since(from);
  if (!failure) {
    put(up, true);
    return true;
  }
  put(error, failure);
  put(done, get(asked));
  put(failed_start, start);
  put(busy, false);
  return false;
}

static void
task(void)
{
  for (;;) {
    const uint32_t generation = get(stops);
    if (generation != seen_stops) {
      if (up) {
        stackchan_camera_port_deinit();
        put(up, false);
      }
      wipe();
      put(seen_stops, generation);
      put(busy, false);
    }
    const uint32_t start = get(starts);
    if (!get(want_on) || failed_start == start || (!up && !bring_up(start))) {
      stackchan_camera_port_sleep_ms(STACKCHAN_CAMERA_IDLE_MS);
      continue;
    }
    look(generation);
    stack_free = stackchan_camera_port_stack_free();
    stackchan_camera_port_sleep_ms(get(interval));
  }
}

bool
stackchan_camera_start(int interval_ms)
{
  put(interval, interval_ms);
  if (want_on && get(failed_start) != starts) return true;
  if (!thumbs) thumbs = stackchan_camera_port_alloc(THUMBS);
  if (!jpeg) jpeg = stackchan_camera_port_alloc(STACKCHAN_CAMERA_JPEG_BYTES);
  if (!thumbs || !jpeg) {
    put(error, "memory");
    return false;
  }
  if (!spawned) spawned = stackchan_camera_port_spawn(task);
  if (!spawned) {
    put(error, "task");
    return false;
  }
  put(starts, starts + 1);
  put(want_on, true);
  return true;
}

void
stackchan_camera_stop(void)
{
  if (!get(want_on)) return;
  put(want_on, false);
  put(stops, stops + 1);
}

static bool
shot_pending(void)
{
  return asked != get(done) && asked_stops == get(stops);
}

stackchan_camera_state_t
stackchan_camera_state(void)
{
  if (!get(want_on)) return get(busy) ? STACKCHAN_CAMERA_STOPPING : STACKCHAN_CAMERA_OFF;
  if (get(failed_start) == starts) return STACKCHAN_CAMERA_FAILED;
  if (!get(up) || get(seen_stops) != get(stops)) return STACKCHAN_CAMERA_STARTING;
  return shot_pending() ? STACKCHAN_CAMERA_SHOOTING : STACKCHAN_CAMERA_ON;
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
  if (!get(want_on)) return NULL;
  const uint32_t count = get(thumb_count);
  if (!count || get(thumb_stops) != get(stops)) return NULL;
  return thumbs + (count % 2) * STACKCHAN_CAMERA_THUMB_BYTES;
}

bool
stackchan_camera_shoot(int quality)
{
  if (!get(want_on) || get(failed_start) == starts || shot_pending()) return false;
  asked_quality = quality;
  put(asked_stops, stops);
  put(asked, asked + 1);
  return true;
}

size_t
stackchan_camera_jpeg_size(void)
{
  if (!get(want_on) || get(done) != asked || get(photo_for) != asked || get(photo_stops) != get(stops)) return 0;
  return get(photo_size);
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
  stackchan_camera_port_memory(&internal_free, &internal_least);
  snprintf(line, sizeof line,
           "%s,error:%.40s,init_ms:%d,frames:%d,dropped:%d,frame_ms:%d,jpeg_ms:%d,jpeg_bytes:%d,stack_free:%d,internal_free:%d,internal_least:%d",
           stackchan_camera_state_name(), get(error), init_ms, frames, dropped, frame_ms, jpeg_ms, jpeg_bytes, stack_free,
           internal_free, internal_least);
  return line;
}

#if defined(PICORB_VM_MRUBY)
#include "mruby/stackchan_camera.c"
#endif
