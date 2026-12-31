#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "moqt.h"
#include "multicore_task.h"
#include "sdu_streams.h"
#include "stackchan_live.h"
#include "../../mrbgems/picoruby-stackchan-live/include/live_door.h"
#include "../../mrbgems/picoruby-stackchan-live/include/stackchan_live_port.h"
#include "../../mrbgems/picoruby-stackchan-camera/include/stackchan_camera.h"
#include "../../mrbgems/picoruby-stackchan-camera/include/stackchan_camera_port.h"

#define PARTS      4096
#define TOLD       16

typedef struct {
  uint8_t bytes[STACKCHAN_LIVE_SDU_BYTES];
  size_t count;
  double arrives;
} part_t;

typedef struct {
  multicore_step_fn step;
  double next;
  bool woken;
} runner_t;

static uint8_t picture[STACKCHAN_CAMERA_FRAME_BYTES], picture_room[1 << 17], request_rooms[3][1024], *kept[8];
static size_t kept_size[8];
static part_t air[PARTS];
static moqt_subgroup_t shown_picture;
static uint32_t picture_stream;
static int pictures_begun;
static moqt_control_t requests[3];
static struct { uint8_t bytes[STACKCHAN_LIVE_HEARD_BYTES]; size_t count; } told[TOLD];
static int told_first, told_last;
static const char *answer = "ok";
static runner_t camera, live;
static void (*on_change)(void);
static double now_ms, free_at, rate = 20000;
static int first, last, frames, link_number, link_kept, cut_at = -1, kept_count, jpeg_bytes = 3000, sound_ms, dump, packets_ahead = STACKCHAN_LIVE_PACKETS_AHEAD;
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

void stackchan_live_port_watch_door(void) {}
bool stackchan_live_port_open(int psm, void (*wake)(void)) { on_change = wake; return psm == 0xD1; }
int stackchan_live_port_link(void) { return link_number; }

static void
tell(const sdu_t *sdu)
{
  uint8_t packet[STACKCHAN_LIVE_HEARD_BYTES];
  size_t used = sdu_streams_write_head(packet, sdu);
  if (sdu->size) memcpy(packet + used, sdu->bytes, sdu->size);
  used += sdu->size;
  if (told_last - told_first == TOLD) exit(4);
  memcpy(told[told_last % TOLD].bytes, packet, used);
  told[told_last++ % TOLD].count = used;
  on_change();
}

static void
tell_stream(uint32_t stream, const uint8_t *message, size_t size)
{
  for (size_t at = 0; at < size; at += 9) {
    tell(&(sdu_t){.kind = SDU_STREAM, .stream = stream, .bytes = message + at, .size = size - at < 9 ? size - at : 9});
  }
}

static void
connect_again(void)
{
  uint8_t message[64];
  if (live_door_knock(true, true, 16) != LIVE_DOOR_IN) {
    printf("refused now=%d\n", (int)now_ms);
    return;
  }
  link_number = ++link_kept;
  first = last = 0;
  told_first = told_last = 0;
  free_at = now_ms;
  picture_stream = 0;
  pictures_begun = 0;
  for (int i = 0; i < 3; i++) moqt_control_open(&requests[i], request_rooms[i], sizeof request_rooms[i]);
  on_change();
  if (strcmp(answer, "mute")) tell_stream(2, message, moqt_write_setup(message, sizeof message, (moqt_text_t){(const uint8_t *)"viewer", 6}));
}

void
stackchan_live_port_close(void)
{
  closed = true;
  link_number = 0;
}

static int
packets_of(size_t count)
{
  return (int)(count + 2 + 4 + STACKCHAN_LIVE_ACL_BYTES - 1) / STACKCHAN_LIVE_ACL_BYTES;
}

bool
stackchan_live_port_ready(void)
{
  int flying = 0;
  for (int i = first; i < last; i++) flying += packets_of(air[i % PARTS].count);
  return link_number && flying <= packets_ahead;
}

bool
stackchan_live_port_send(int link, const uint8_t *head, size_t head_count, const uint8_t *bytes, size_t count)
{
  if (link != link_number || !link || locked || head_count + count > STACKCHAN_LIVE_SDU_BYTES) exit(7);
  if (parts_sent++ == cut_at) {
    link_number = 0;
    return true;
  }
  part_t *part = &air[last++ % PARTS];
  part->count = head_count + count;
  memcpy(part->bytes, head, head_count);
  if (count) memcpy(part->bytes + head_count, bytes, count);
  free_at = (free_at > now_ms ? free_at : now_ms) + (double)(part->count + 2 + 4 + 4 * packets_of(part->count)) * 1000 / rate;
  part->arrives = free_at;
  return true;
}

size_t
stackchan_live_port_hear(int link, uint8_t *to)
{
  if (link != link_number || told_first == told_last) return 0;
  const size_t count = told[told_first % TOLD].count;
  memcpy(to, told[told_first++ % TOLD].bytes, count);
  return count;
}

static void
show(const moqt_object_t *object, const uint8_t *body)
{
  static uint8_t shown[STACKCHAN_CAMERA_LIVE_BYTES];
  int at = 0;
  if (object->object || object->subgroup || object->has_priority || object->status || !object->end_of_group) exit(3);
  printf("got link=%d kind=%d number=%u time=%u at=%d size=%u\n", link_kept, (int)object->track, (unsigned)object->group, (unsigned)object->timestamp,
         (int)now_ms, (unsigned)object->size);
  if (object->track == STACKCHAN_LIVE_SOUND) {
    for (uint32_t i = 0; i < object->size; i++) if (body[i] != (uint8_t)(object->timestamp + i)) exit(6);
    return;
  }
  for (uint32_t from = 0; at < STACKCHAN_CAMERA_LIVE_BYTES; from += 5)
    for (int run = body[from]; run; run--, at += 4) memcpy(shown + at, body + from + 1, 4);
  if (dump && !--dump) fwrite(shown, 1, sizeof shown, stderr);
}

static void
answer_publish(const moqt_publish_t *publish, uint32_t stream)
{
  uint8_t message[64];
  const moqt_end_t no = {.code = 0x20};
  printf("publish now=%d link=%d,track=%d,name=%.*s,request=%d,stream=%d,timescale=%d,priority=%d,order=%d,largest=%d\n", (int)now_ms, link_kept,
         (int)publish->track, (int)publish->name.size, publish->name.bytes, (int)publish->request, (int)stream, (int)publish->timescale,
         (int)publish->priority, (int)publish->group_order, publish->has_largest ? (int)publish->largest_group : -1);
  if (!strcmp(answer, "ok")) tell_stream(stream, message, moqt_write_request_ok(message, sizeof message));
  if (!strcmp(answer, "no")) tell_stream(stream, message, moqt_write_request_error(message, sizeof message, &no));
  if (!strcmp(answer, "bad")) tell_stream(stream, (const uint8_t *)"\x02", 2);
}

static void
hear_request(int which, const sdu_t *sdu)
{
  moqt_control_t *request = &requests[which];
  moqt_publish_t publish;
  moqt_end_t done;
  moqt_text_t implementation;
  for (size_t at = 0, used; at < sdu->size; at += used) {
    if (moqt_control_feed(request, sdu->bytes + at, sdu->size - at, &used)) exit(3);
    if (!request->whole) continue;
    const moqt_text_t body = moqt_control_body(request);
    if (request->type == MOQT_SETUP && !moqt_read_setup(body, &implementation)) printf("setup now=%d by=%.*s\n", (int)now_ms, (int)implementation.size, implementation.bytes);
    else if (request->type == MOQT_PUBLISH && !moqt_read_publish(body, &publish)) answer_publish(&publish, sdu->stream);
    else if (request->type == MOQT_PUBLISH_DONE && !moqt_read_publish_done(body, &done) && sdu->kind == SDU_LAST)
      printf("done now=%d stream=%d,status=%d,streams=%d,begun=%d,why=%.*s\n", (int)now_ms, (int)sdu->stream, (int)done.code, (int)done.count, pictures_begun,
             (int)done.reason.size, done.reason.bytes);
    else exit(3);
  }
}

static void
hear_picture(const sdu_t *sdu)
{
  if (sdu->stream != picture_stream) {
    if (sdu->stream != 7 + 4 * (uint32_t)pictures_begun++) exit(3);
    picture_stream = sdu->stream;
    moqt_subgroup_open(&shown_picture, picture_room, sizeof picture_room);
  }
  for (size_t at = 0, used; at < sdu->size; at += used) {
    if (moqt_subgroup_feed(&shown_picture, sdu->bytes + at, sdu->size - at, &used)) exit(3);
    if (shown_picture.whole) show(&shown_picture.object, moqt_subgroup_payload(&shown_picture));
  }
  if (sdu->kind == SDU_LAST && moqt_subgroup_end(&shown_picture)) exit(3);
}

static void
hear(const part_t *part)
{
  sdu_t sdu;
  moqt_object_t object;
  moqt_text_t payload;
  if (!sdu_streams_read(part->bytes, part->count, &sdu)) exit(3);
  if (sdu.kind == SDU_DATAGRAM) {
    if (moqt_read_datagram(sdu.bytes, sdu.size, &object, &payload)) exit(3);
    show(&object, payload.bytes);
  } else if (sdu.kind == SDU_CLOSE) printf("close now=%d code=%d\n", (int)now_ms, (int)sdu.code);
  else if (sdu.kind == SDU_RESET) printf("reset now=%d stream=%d,code=%d,current=%d\n", (int)now_ms, (int)sdu.stream, (int)sdu.code, sdu.stream == picture_stream);
  else if (sdu.stream == 3 || sdu.stream == 1 || sdu.stream == 5) hear_request((int)sdu.stream / 2, &sdu);
  else hear_picture(&sdu);
}

static void
arrive(void)
{
  while (first < last && air[first % PARTS].arrives <= now_ms) hear(&air[first++ % PARTS]);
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
  uint8_t block[STACKCHAN_LIVE_SOUND_BYTES];
  const size_t size = 4 + (size_t)sound_ms * 4;
  for (size_t i = 0; i < size; i++) block[i] = (uint8_t)((uint32_t)now_ms + i);
  stackchan_live_hear(block, size, (uint32_t)now_ms);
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
    if (!strcmp(argv[i], "ahead")) packets_ahead = number;
    if (!strcmp(argv[i], "refuse")) stackchan_live_refuse_sound(number);
    if (!strcmp(argv[i], "dump")) dump = number;
    if (!strcmp(argv[i], "cut")) cut_at = number;
    if (!strcmp(argv[i], "start")) printf("start %d %d\n", stackchan_camera_start(number), stackchan_live_start(40));
    if (!strcmp(argv[i], "answer")) answer = value;
    if (!strcmp(argv[i], "tell")) tell(&(sdu_t){.kind = (uint8_t)number, .stream = (uint32_t)atoi(strchr(value, ',') + 1), .code = 1});
    if (!strcmp(argv[i], "knock")) printf("%d\n", live_door_knock(number & 1, number & 2, number >> 2));
    if (!strcmp(argv[i], "ask")) {
      const uint32_t made = live_door_ask((uint32_t)strtoul(value, NULL, 10));
      printf("made=%d shown=%d asked=%d\n", (int)made, live_door_number(), live_door_asked());
    }
    if (!strcmp(argv[i], "answered")) live_door_answered();
    if (!strcmp(argv[i], "number")) printf("%d\n", live_door_number());
    if (!strcmp(argv[i], "stop")) { stackchan_live_stop(); stackchan_camera_stop(); }
    if (!strcmp(argv[i], "link")) connect_again();
    if (!strcmp(argv[i], "run")) run(number);
    if (!strcmp(argv[i], "say")) say(value ? value : "said");
  }
  return 0;
}
