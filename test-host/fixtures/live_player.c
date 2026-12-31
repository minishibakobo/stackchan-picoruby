#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "live_chunk.h"
#include "multicore_task.h"
#include "stackchan_live.h"
#include "../../mrbgems/picoruby-stackchan-live/include/stackchan_live_port.h"
#include "../../mrbgems/picoruby-stackchan-camera/include/stackchan_camera.h"
#include "../../mrbgems/picoruby-stackchan-camera/include/stackchan_camera_port.h"

#define PARTS      4096
#define IN_THE_AIR 3000

typedef struct {
  uint8_t kind, bytes[STACKCHAN_LIVE_PART_BYTES];
  size_t count;
  double arrives;
} part_t;

typedef struct {
  multicore_step_fn step;
  double next;
  bool woken;
} runner_t;

static uint8_t picture[STACKCHAN_CAMERA_FRAME_BYTES], room[2][1 << 17], *kept[8];
static size_t kept_size[8];
static part_t air[PARTS];
static live_chunk_reader_t readers[2];
static runner_t camera, live;
static void (*on_change)(void);
static double now_ms, free_at, rate = 20000;
static int first, last, frames, link_number, link_kept, cut_at = -1, kept_count, jpeg_bytes = 3000, sound_ms, dump;
static long parts_sent;
static uint32_t next_sound;
static bool locked, closed;

void MULTICORE_lock(multicore_lock_t *lock) { (void)lock; if (locked) exit(9); locked = true; }
void MULTICORE_unlock(multicore_lock_t *lock) { (void)lock; locked = false; }
void MULTICORE_task_wake(multicore_task_t *task) { (void)task; live.woken = true; }
int MULTICORE_task_stack_free(multicore_task_t *task) { (void)task; return 7000; }
void stackchan_ear_port_duck(int on) { (void)on; }
void stackchan_ear_port_cut(void) {}
const char *stackchan_camera_port_init(void) { return NULL; }
void stackchan_camera_port_deinit(void) {}
void stackchan_camera_port_return(stackchan_camera_frame_t *frame) { (void)frame; }
int64_t stackchan_camera_port_now_us(void) { return (int64_t)(now_ms * 1000); }
void stackchan_camera_port_memory(int *internal_free, int *internal_least) { *internal_free = *internal_least = 0; }
size_t stackchan_camera_port_encode(const stackchan_camera_frame_t *f, int q, uint8_t *o, size_t r) { (void)f; (void)q; (void)o; (void)r; return 0; }
void *stackchan_live_port_alloc(size_t bytes) { return stackchan_camera_port_alloc(bytes); }

void *
stackchan_camera_port_alloc(size_t bytes)
{
  kept_size[kept_count] = bytes;
  return kept[kept_count++] = calloc(1, bytes);
}

int
MULTICORE_task_start(multicore_task_t *task, const multicore_task_config_t *config)
{
  if (task->alive) return 0;
  task->alive = 1;
  runner_t *runner = strcmp(config->name, "camera") ? &live : &camera;
  *runner = (runner_t){.step = config->step, .next = now_ms};
  return 0;
}

bool
stackchan_camera_port_take(stackchan_camera_frame_t *frame)
{
  frames++;
  for (int y = 0; y < STACKCHAN_CAMERA_HEIGHT; y++)
    for (int x = 0; x < STACKCHAN_CAMERA_WIDTH; x++) {
      uint8_t *at = picture + (y * STACKCHAN_CAMERA_WIDTH + x) * 2;
      at[0] = (uint8_t)((x / 160 * 20 + y / 24 * 7 + frames) % 200 + (x % 2 ? 4 : 0) + (y % 2 ? 8 : 0));
      at[1] = (uint8_t)(x % 2 ? 90 + y / 24 : 160 - x / 160 * 9);
    }
  *frame = (stackchan_camera_frame_t){.data = picture, .size = sizeof picture, .handle = picture};
  return true;
}

size_t
stackchan_camera_port_encode_live(const uint8_t *yuv, int quality, uint8_t *out, size_t size)
{
  size_t used = 0;
  if (locked || quality != 40) exit(8);
  for (int at = 0; at < STACKCHAN_CAMERA_LIVE_BYTES;) {
    int run = 1;
    while (run < 255 && at + run * 4 < STACKCHAN_CAMERA_LIVE_BYTES && !memcmp(yuv + at, yuv + at + run * 4, 4)) run++;
    if (used + 5 > size) return 0;
    out[used++] = (uint8_t)run;
    memcpy(out + used, yuv + at, 4);
    used += 4;
    at += run * 4;
  }
  if ((size_t)jpeg_bytes < used) return used;
  if ((size_t)jpeg_bytes <= size) memset(out + used, 0, (size_t)jpeg_bytes - used);
  return (size_t)jpeg_bytes;
}

bool stackchan_live_port_open(int psm, void (*wake)(void)) { on_change = wake; return psm == 0xD1; }
int stackchan_live_port_link(void) { return link_number; }

static void
connect_again(void)
{
  link_number = ++link_kept;
  first = last = 0;
  free_at = now_ms;
  for (int i = 0; i < 2; i++) live_chunk_open(&readers[i], room[i], sizeof room[i]);
  on_change();
}

void
stackchan_live_port_close(void)
{
  closed = true;
  link_number = 0;
}

int
stackchan_live_port_room(void)
{
  size_t flying = 0;
  if (!link_number) return 0;
  for (int i = first; i < last; i++) flying += air[i % PARTS].count;
  return flying + STACKCHAN_LIVE_PART_BYTES > IN_THE_AIR ? 0 : STACKCHAN_LIVE_PART_BYTES;
}

bool
stackchan_live_port_send(int link, uint8_t kind, const uint8_t *bytes, size_t count)
{
  if (link != link_number || !link || locked || count > STACKCHAN_LIVE_PART_BYTES) exit(7);
  if (parts_sent++ == cut_at) {
    link_number = 0;
    return true;
  }
  part_t *part = &air[last++ % PARTS];
  part->kind = kind;
  part->count = count;
  memcpy(part->bytes, bytes, count);
  free_at = (free_at > now_ms ? free_at : now_ms) + (double)(count + 3) * 1000 / rate;
  part->arrives = free_at;
  return true;
}

static void
show(const live_chunk_reader_t *reader)
{
  static uint8_t shown[STACKCHAN_CAMERA_LIVE_BYTES];
  const live_chunk_t *chunk = &reader->chunk;
  const uint8_t *body = live_chunk_body(reader);
  int at = 0;
  printf("got link=%d kind=%d number=%u time=%u at=%d size=%u\n", link_kept, chunk->kind, chunk->number, chunk->time_ms, (int)now_ms, chunk->size);
  if (chunk->kind == LIVE_CHUNK_SOUND) {
    for (uint32_t i = 0; i < chunk->size; i++) if (body[i] != (uint8_t)(chunk->time_ms + i)) exit(6);
    return;
  }
  for (uint32_t from = 0; at < STACKCHAN_CAMERA_LIVE_BYTES; from += 5)
    for (int run = body[from]; run; run--, at += 4) memcpy(shown + at, body + from + 1, 4);
  if (dump && !--dump) fwrite(shown, 1, sizeof shown, stderr);
}

static void
arrive(void)
{
  while (first < last && air[first % PARTS].arrives <= now_ms) {
    const part_t *part = &air[first++ % PARTS];
    live_chunk_reader_t *reader = &readers[part->kind - 1];
    for (size_t used = 0; used < part->count;) {
      used += live_chunk_feed(reader, part->bytes + used, part->count - used);
      if (reader->whole) show(reader);
    }
  }
}

static void
run_once(runner_t *runner)
{
  while (runner->step && (runner->woken || runner->next <= now_ms)) {
    runner->woken = false;
    const int32_t wait = runner->step(NULL);
    runner->next = wait == MULTICORE_TASK_UNTIL_WOKEN ? 1e12 : now_ms + wait;
    if (wait > 0) break;
  }
}

static void
speak(void)
{
  if (!sound_ms || now_ms < next_sound) return;
  next_sound += (uint32_t)sound_ms;
  uint8_t *body = stackchan_live_take(LIVE_CHUNK_SOUND);
  if (!body) return;
  const size_t size = (size_t)sound_ms * 4;
  for (size_t i = 0; i < size; i++) body[i] = (uint8_t)((uint32_t)now_ms + i);
  stackchan_live_give(LIVE_CHUNK_SOUND, body, size, (uint32_t)now_ms);
}

static void
run(int ms)
{
  for (const double end = now_ms + ms; now_ms < end; now_ms += 1) {
    arrive();
    speak();
    run_once(&camera);
    run_once(&live);
  }
}

static void
say(const char *label)
{
  int left = 0;
  for (int k = 0; k < kept_count; k++) for (size_t i = 0; i < kept_size[k]; i++) left += kept[k][i] != 0;
  printf("%s now=%d frames=%d closed=%d left=%d %s\n", label, (int)now_ms, frames, closed, left, stackchan_live_report());
}

int
main(int argc, char **argv)
{
  for (int i = 1; i < argc; i++) {
    char *value = strchr(argv[i], '=');
    if (value) *value++ = 0;
    const int number = value ? atoi(value) : 0;
    if (!strcmp(argv[i], "rate")) rate = number;
    if (!strcmp(argv[i], "jpeg")) jpeg_bytes = number;
    if (!strcmp(argv[i], "sound")) { sound_ms = number; next_sound = (uint32_t)now_ms; }
    if (!strcmp(argv[i], "dump")) dump = number;
    if (!strcmp(argv[i], "cut")) cut_at = number;
    if (!strcmp(argv[i], "start")) printf("start %d %d\n", stackchan_camera_start(number), stackchan_live_start(40));
    if (!strcmp(argv[i], "stop")) { stackchan_live_stop(); stackchan_camera_stop(); }
    if (!strcmp(argv[i], "link")) connect_again();
    if (!strcmp(argv[i], "run")) run(number);
    if (!strcmp(argv[i], "say")) say(value ? value : "said");
  }
  return 0;
}
