#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "multicore_task.h"
#include "../../mrbgems/picoruby-stackchan_logic/include/stackchan_desk.h"
#include "../../mrbgems/picoruby-stackchan-camera/include/stackchan_camera.h"
#include "../../mrbgems/picoruby-stackchan-camera/include/stackchan_camera_port.h"
#include "../../mrbgems/picoruby-stackchan-live/include/stackchan_live.h"

static uint8_t picture[STACKCHAN_CAMERA_FRAME_BYTES];
static size_t picture_size = STACKCHAN_CAMERA_FRAME_BYTES;
static uint8_t photo[STACKCHAN_CAMERA_JPEG_BYTES + 1];
static size_t photo_size = 5000;
static uint8_t *kept[8];
static size_t kept_size[8];
static int kept_count, inits, deinits, takes, returns, spawns, slept_ms, last_quality, stop_in_encode;
static bool take_fails;
static const char *init_error;
static multicore_step_fn step;
static int64_t now_us;

static bool locked;
void MULTICORE_lock(multicore_lock_t *lock) { (void)lock; if (locked) exit(9); locked = true; }
void MULTICORE_unlock(multicore_lock_t *lock) { (void)lock; locked = false; }
bool stackchan_live_wants(int kind) { (void)kind; return false; }
int stackchan_live_quality(void) { return 0; }
uint8_t *stackchan_live_take(int kind) { (void)kind; return NULL; }
void stackchan_live_give(int kind, uint8_t *body, size_t size, uint32_t time_ms) { (void)kind; (void)body; (void)size; (void)time_ms; }
size_t stackchan_camera_port_encode_live(const uint8_t *yuv, int quality, uint8_t *out, size_t room) { (void)yuv; (void)quality; (void)out; (void)room; return 0; }
void stackchan_ear_port_duck(int on) { (void)on; }
void stackchan_ear_port_cut(void) {}

const char *stackchan_camera_port_init(void) { if (locked) exit(8); inits++; now_us += 260000; return init_error; }
void stackchan_camera_port_deinit(void) { deinits++; }
void stackchan_camera_port_return(stackchan_camera_frame_t *frame) { (void)frame; returns++; }
int64_t stackchan_camera_port_now_us(void) { return now_us; }
int MULTICORE_task_stack_free(multicore_task_t *task) { (void)task; return 9000; }
void stackchan_camera_port_memory(int *internal_free, int *internal_least) { *internal_free = 120000; *internal_least = 110000; }

bool
stackchan_camera_port_take(stackchan_camera_frame_t *frame)
{
  now_us += 40000;
  if (take_fails) return false;
  takes++;
  frame->data = picture;
  frame->size = picture_size;
  frame->handle = picture;
  return true;
}

size_t
stackchan_camera_port_encode(const stackchan_camera_frame_t *frame, int quality, uint8_t *out, size_t room)
{
  (void)frame;
  if (locked) exit(8);
  last_quality = quality;
  now_us += 300000;
  memcpy(out, photo, photo_size < room ? photo_size : room);
  if (stop_in_encode) stackchan_camera_stop();
  return photo_size;
}

void *
stackchan_camera_port_alloc(size_t bytes)
{
  kept_size[kept_count] = bytes;
  return kept[kept_count++] = calloc(1, bytes);
}

int
MULTICORE_task_start(multicore_task_t *task, const multicore_task_config_t *config)
{
  if (!task->alive) spawns++;
  task->alive = 1;
  step = config->step;
  return 0;
}

static void
run(int sleeps)
{
  while (sleeps) {
    const int32_t wait = step(NULL);
    if (wait < 0) exit(7);
    if (wait == 0) continue;
    slept_ms = wait;
    sleeps--;
  }
}

static int
kept_bytes_left(void)
{
  int left = 0;
  for (int k = 0; k < kept_count; k++)
    for (size_t i = 0; i < kept_size[k]; i++) left += kept[k][i] != 0;
  return left;
}

static void
checkerboard(void)
{
  for (int y = 0; y < STACKCHAN_CAMERA_HEIGHT; y++)
    for (int x = 0; x < STACKCHAN_CAMERA_WIDTH; x++) {
      const int light = (x / 8 + y / 8) % 2;
      picture[(y * STACKCHAN_CAMERA_WIDTH + x) * 2] = (uint8_t)((light ? 200 : 20) + (x % 2 ? 4 : -4) + (y / 8 == 29 ? 30 : 0));
      picture[(y * STACKCHAN_CAMERA_WIDTH + x) * 2 + 1] = 255;
    }
  for (size_t i = 0; i < sizeof photo; i++) photo[i] = (uint8_t)(i * 31 % 251 + 1);
}

static void
say(const char *label)
{
  printf("%s state=%s thumb=%d jpeg=%zu left=%d\n", label, stackchan_camera_state_name(), stackchan_camera_thumbnail() != NULL,
         stackchan_camera_jpeg_size(), kept_bytes_left());
}

static void
counts(void)
{
  printf("counts spawns=%d inits=%d deinits=%d takes=%d returns=%d\n", spawns, inits, deinits, takes, returns);
  printf("report %s\n", stackchan_camera_report());
}

static void
on(void)
{
  if (!stackchan_camera_start(STACKCHAN_CAMERA_INTERVAL_MS)) exit(2);
  run(1);
}

static void
parts(size_t size)
{
  const uint8_t *part;
  size_t at = 0, got;
  while ((got = stackchan_camera_jpeg_part(at, size, &part)) > 0) {
    fwrite(part, 1, got, stderr);
    at += got;
  }
}

int
main(int argc, char **argv)
{
  const char *scene = argc > 1 ? argv[1] : "";
  const uint8_t *part;
  checkerboard();
  if (!strcmp(scene, "thumbnail")) {
    say("before");
    on();
    say("on");
    const uint8_t *thumb = stackchan_camera_thumbnail();
    fwrite(thumb, 1, STACKCHAN_CAMERA_THUMB_BYTES, stderr);
    printf("interval %d\n", slept_ms);
  } else if (!strcmp(scene, "photo")) {
    on();
    const bool first = stackchan_camera_shoot(60), again = stackchan_camera_shoot(70);
    printf("shoot %d again %d\n", first, again);
    say("asked");
    run(1);
    say("taken");
    printf("quality %d\n", last_quality);
    parts(2048);
    printf("outside %zu %zu %zu\n", stackchan_camera_jpeg_part(photo_size, 10, &part), stackchan_camera_jpeg_part(photo_size + 1, 10, &part),
           stackchan_camera_jpeg_part(0, 0, &part));
    printf("tail %zu\n", stackchan_camera_jpeg_part(photo_size - 3, 2048, &part));
  } else if (!strcmp(scene, "large")) {
    on();
    photo_size = STACKCHAN_CAMERA_JPEG_BYTES;
    stackchan_camera_shoot(60);
    run(1);
    say("full");
    photo_size = STACKCHAN_CAMERA_JPEG_BYTES + 1;
    stackchan_camera_shoot(60);
    run(1);
    say("over");
    printf("report %s\n", stackchan_camera_report());
    photo_size = 0;
    stackchan_camera_shoot(60);
    run(1);
    say("none");
  } else if (!strcmp(scene, "stop")) {
    on();
    stackchan_camera_shoot(60);
    run(1);
    say("taken");
    stop_in_encode = 1;
    stackchan_camera_shoot(60);
    run(1);
    say("stopped");
    printf("part %zu shoot %d\n", stackchan_camera_jpeg_part(0, 2048, &part), stackchan_camera_shoot(60));
    run(1);
    say("after");
    printf("interval %d\n", slept_ms);
  } else if (!strcmp(scene, "twice")) {
    const bool first = stackchan_camera_start(200), again = stackchan_camera_start(500);
    printf("start %d %d\n", first, again);
    say("asked");
    run(3);
    say("on");
    printf("interval %d\n", slept_ms);
    printf("start %d\n", stackchan_camera_start(200));
    run(1);
  } else if (!strcmp(scene, "restart")) {
    on();
    stackchan_camera_shoot(60);
    run(1);
    stackchan_camera_stop();
    say("stopping");
    stackchan_camera_start(200);
    say("restarted");
    printf("shoot %d\n", stackchan_camera_shoot(80));
    run(1);
    say("again");
    printf("quality %d\n", last_quality);
    stackchan_camera_stop();
    run(1);
    say("off");
    stackchan_camera_start(200);
    run(1);
    say("back");
  } else if (!strcmp(scene, "failed")) {
    init_error = "no_sensor";
    on();
    say("failed");
    printf("shoot %d\n", stackchan_camera_shoot(60));
    run(2);
    printf("report %s\n", stackchan_camera_report());
    init_error = NULL;
    printf("start %d\n", stackchan_camera_start(200));
    say("retry");
    run(1);
    say("on");
  } else if (!strcmp(scene, "dropped")) {
    on();
    take_fails = true;
    stackchan_camera_shoot(60);
    run(1);
    say("lost");
    printf("report %s\n", stackchan_camera_report());
    take_fails = false;
    picture_size = 100;
    run(1);
    picture_size = STACKCHAN_CAMERA_FRAME_BYTES;
    stackchan_camera_shoot(60);
    run(1);
    say("found");
  } else {
    return 1;
  }
  counts();
  return 0;
}
