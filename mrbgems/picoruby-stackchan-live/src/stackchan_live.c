#include <stdio.h>
#include <string.h>

#include "moqt.h"
#include "multicore_task.h"
#include "sdu_streams.h"
#include "spinel_mrbgem/stackchan_logic.h"
#include "stackchan_desk.h"

#include "../include/live_door.h"
#include "../include/stackchan_live.h"
#include "../include/stackchan_live_port.h"

#define PICTURE_SLOTS 3
#define SOUND_SLOTS   16
#define HEAD_ROOM     32
#define PICTURE_ROOM  (HEAD_ROOM + STACKCHAN_LIVE_PICTURE_BYTES)
#define SOUND_ROOM    (HEAD_ROOM + STACKCHAN_LIVE_SOUND_BYTES)
#define PICTURES      (PICTURE_SLOTS * PICTURE_ROOM)
#define SHELVES       (PICTURES + SOUND_SLOTS * SOUND_ROOM)
#define PART_BYTES    (STACKCHAN_LIVE_SDU_BYTES - SDU_STREAMS_HEAD_BYTES)
#define MESSAGE_BYTES 128
#define ANSWER_BYTES  256
#define STACK_BYTES   8192
#define BUSY_MS       10

#define TIMESCALE        1000
#define PICTURE_PRIORITY 128

#define VIEWER_CONTROL 2
#define OWN_CONTROL    3
#define ASK_SOUND      1
#define ASK_PICTURE    5
#define FIRST_DATA     7
#define OF_ONE_KIND    4

enum { TURN_SOUND = 1, TURN_PICTURE, TURN_HELLO, TURN_ASK_SOUND, TURN_ASK_PICTURE, TURN_RESET, TURN_END_SOUND, TURN_END_PICTURE, TURN_GOODBYE, TURN_HANG_UP };
enum { FROM_CONTROL, FROM_SOUND, FROM_PICTURE, LISTENED };

_Static_assert(HEAD_ROOM + STACKCHAN_LIVE_SOUND_BYTES <= PART_BYTES, "a sound fits one packet");

#define TEXT(words) ((moqt_text_t){(const uint8_t *)(words), sizeof(words) - 1})

static uint8_t *shelves;
static multicore_task_t task;
static moqt_control_t answers[LISTENED];
static uint8_t answer_rooms[LISTENED][ANSWER_BYTES];
static int link_heard;

static size_t
room_of(int kind)
{
  return kind == STACKCHAN_LIVE_SOUND ? SOUND_ROOM : PICTURE_ROOM;
}

static uint8_t *
shelf_of(int kind)
{
  return shelves + (kind == STACKCHAN_LIVE_SOUND ? PICTURES : 0);
}

static void
wake(void)
{
  MULTICORE_task_wake(&task);
}

static bool
send_packet(int link, const sdu_t *sdu)
{
  uint8_t head[1 + 2 * sizeof(uint32_t)];
  return stackchan_live_port_send(link, head, sdu_streams_write_head(head, sdu), sdu->bytes, sdu->size);
}

static bool
send_message(int link, uint32_t stream, bool last, const uint8_t *message, size_t size)
{
  return send_packet(link, &(sdu_t){.kind = last ? SDU_LAST : SDU_STREAM, .stream = stream, .bytes = message, .size = size});
}

static bool
send_media(int link, int kind)
{
  intptr_t slot = 0, at = 0, count = 0, stream = 0;
  bool last = false;
  STACKCHAN_ASK(NULL, live_sending(&slot));
  STACKCHAN_ASK(NULL, live_at(&at));
  STACKCHAN_ASK(NULL, live_count(&count));
  STACKCHAN_ASK(NULL, live_last(&last));
  STACKCHAN_ASK(NULL, live_picture_stream(&stream));
  const bool sound = kind == STACKCHAN_LIVE_SOUND;
  return send_packet(link, &(sdu_t){
    .kind = sound ? SDU_DATAGRAM : last ? SDU_LAST : SDU_STREAM, .stream = sound ? 0 : (uint32_t)stream,
    .bytes = shelf_of(kind) + slot * (intptr_t)room_of(kind) + at, .size = (size_t)count,
  });
}

static bool
send_ask(int link, int kind)
{
  uint8_t message[MESSAGE_BYTES];
  intptr_t largest = 0;
  const bool sound = kind == STACKCHAN_LIVE_SOUND;
  STACKCHAN_ASK(NULL, live_last_number(kind, &largest));
  const moqt_publish_t publish = {
    .request = sound ? 1 : 3, .track = (uint64_t)kind, .space = {TEXT("stackchan"), TEXT("live")}, .space_fields = 2,
    .name = sound ? TEXT("sound") : TEXT("camera"), .has_largest = largest >= 0, .largest_group = largest >= 0 ? (uint64_t)largest : 0,
    .timescale = TIMESCALE, .priority = sound ? 0 : PICTURE_PRIORITY, .group_order = sound ? MOQT_ASCENDING : MOQT_DESCENDING,
  };
  return send_message(link, sound ? ASK_SOUND : ASK_PICTURE, false, message, moqt_write_publish(message, sizeof message, &publish));
}

static bool
send_end(int link, int kind)
{
  uint8_t message[MESSAGE_BYTES];
  intptr_t streams = 0, refused = 0;
  STACKCHAN_ASK(NULL, live_streams(kind, &streams));
  if (kind == STACKCHAN_LIVE_SOUND) STACKCHAN_ASK(NULL, live_refused(&refused));
  const moqt_end_t done = {
    .code = refused ? MOQT_INTERNAL_ERROR : MOQT_TRACK_ENDED, .count = (uint64_t)streams,
    .reason = refused == 0 ? TEXT("") : refused == STACKCHAN_LIVE_IN_USE ? TEXT("the microphone is in use") : TEXT("the microphone did not start"),
  };
  return send_message(link, kind == STACKCHAN_LIVE_SOUND ? ASK_SOUND : ASK_PICTURE, true, message, moqt_write_publish_done(message, sizeof message, &done));
}

static bool
send_turn(int link, int turn)
{
  uint8_t message[MESSAGE_BYTES];
  intptr_t value = 0;
  switch (turn) {
  case TURN_HELLO:
    return send_message(link, OWN_CONTROL, false, message, moqt_write_setup(message, sizeof message, TEXT("picoruby-moqt")));
  case TURN_ASK_SOUND: case TURN_ASK_PICTURE:
    return send_ask(link, turn == TURN_ASK_SOUND ? STACKCHAN_LIVE_SOUND : STACKCHAN_LIVE_PICTURE);
  case TURN_RESET:
    STACKCHAN_ASK(NULL, live_cut(&value));
    return send_packet(link, &(sdu_t){.kind = SDU_RESET, .stream = (uint32_t)value, .code = MOQT_CANCELLED});
  case TURN_END_SOUND: case TURN_END_PICTURE:
    return send_end(link, turn == TURN_END_SOUND ? STACKCHAN_LIVE_SOUND : STACKCHAN_LIVE_PICTURE);
  case TURN_GOODBYE:
    STACKCHAN_ASK(NULL, live_code(&value));
    return send_packet(link, &(sdu_t){.kind = SDU_CLOSE, .code = (uint32_t)value});
  }
  return send_media(link, turn);
}

static bool
take_a_turn(int link)
{
  intptr_t turn = 0;
  STACKCHAN_ASK(NULL, live_turn(PART_BYTES, &turn));
  if (turn == TURN_HANG_UP) stackchan_live_port_close();
  if (turn == 0 || turn == TURN_HANG_UP || !send_turn(link, (int)turn)) return false;
  STACKCHAN_ASK(NULL, live_sent());
  return true;
}

static int
hear_message(int from)
{
  const moqt_control_t *control = &answers[from];
  const moqt_text_t body = moqt_control_body(control);
  moqt_text_t implementation;
  moqt_end_t error;
  bool answered = false;
  if (from == FROM_CONTROL) {
    if (control->type != MOQT_SETUP) return MOQT_UNEXPECTED_MESSAGE;
    STACKCHAN_ASK(NULL, live_hear_setup());
    return moqt_read_setup(body, &implementation);
  }
  STACKCHAN_ASK(NULL, live_answered(from, &answered));
  if (answered || (control->type != MOQT_REQUEST_OK && control->type != MOQT_REQUEST_ERROR)) return MOQT_UNEXPECTED_MESSAGE;
  const bool agreed = control->type == MOQT_REQUEST_OK;
  const int wrong = agreed ? moqt_read_request_ok(body) : moqt_read_request_error(body, &error);
  if (!wrong) STACKCHAN_ASK(NULL, live_answer(from, agreed));
  return wrong;
}

static int
hear_stream(int from, const sdu_t *sdu)
{
  bool answered = false;
  for (size_t at = 0, used; at < sdu->size; at += used) {
    int wrong = moqt_control_feed(&answers[from], sdu->bytes + at, sdu->size - at, &used);
    if (!wrong && answers[from].whole) wrong = hear_message(from);
    if (wrong) return wrong;
  }
  if (sdu->kind == SDU_STREAM) return 0;
  if (from == FROM_CONTROL) return MOQT_CLOSED_CONTROL_STREAM;
  STACKCHAN_ASK(NULL, live_answered(from, &answered));
  if (sdu->kind != SDU_LAST || !answered) STACKCHAN_ASK(NULL, live_answer(from, false));
  return 0;
}

static int
hear_packet(const uint8_t *packet, size_t count)
{
  sdu_t sdu;
  if (!sdu_streams_read(packet, count, &sdu)) return MOQT_INVALID_STREAM_HEADER;
  if (sdu.kind == SDU_CLOSE) stackchan_live_port_close();
  if (sdu.kind == SDU_CLOSE || sdu.kind == SDU_DATAGRAM) return 0;
  if (sdu.kind == SDU_STOP && sdu.stream >= FIRST_DATA && sdu.stream % OF_ONE_KIND == OWN_CONTROL) return 0;
  if (sdu.stream == VIEWER_CONTROL || (sdu.kind == SDU_STOP && sdu.stream == OWN_CONTROL)) return hear_stream(FROM_CONTROL, &sdu);
  if (sdu.stream == ASK_SOUND) return hear_stream(FROM_SOUND, &sdu);
  if (sdu.stream == ASK_PICTURE) return hear_stream(FROM_PICTURE, &sdu);
  return MOQT_UNEXPECTED_MESSAGE;
}

static void
listen(int link)
{
  uint8_t packet[STACKCHAN_LIVE_HEARD_BYTES];
  if (link != link_heard) for (int i = 0; i < LISTENED; i++) moqt_control_open(&answers[i], answer_rooms[i], ANSWER_BYTES);
  link_heard = link;
  for (size_t count; (count = stackchan_live_port_hear(link, packet));) {
    const int wrong = hear_packet(packet, count);
    if (wrong) STACKCHAN_ASK(NULL, live_fail(wrong < 0 ? MOQT_UNEXPECTED_MESSAGE : wrong));
  }
}

static int32_t
step(void *context)
{
  bool wipe = false, late = false, waiting = false;
  (void)context;
  STACKCHAN_ASK(NULL, live_wipe(&wipe));
  if (wipe) memset(shelves, 0, SHELVES);
  const int link = stackchan_live_port_link();
  STACKCHAN_ASK(NULL, live_linked(link));
  listen(link);
  if (stackchan_live_port_ready() && take_a_turn(link)) return 0;
  STACKCHAN_ASK(NULL, live_late(&late));
  if (late) stackchan_live_port_close();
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
  live_door_open();
  stackchan_live_port_watch_door();
  wake();
  return true;
}

void
stackchan_live_stop(void)
{
  live_door_shut();
  STACKCHAN_ASK(NULL, live_close());
  if (!shelves) return;
  stackchan_live_port_watch_door();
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
  return slot < 0 ? NULL : shelf_of(kind) + slot * (intptr_t)room_of(kind) + HEAD_ROOM;
}

static size_t
write_head(uint8_t *head, int kind, size_t size, uint32_t time_ms)
{
  intptr_t number = 0;
  STACKCHAN_ASK(NULL, live_number(kind, &number));
  const moqt_object_t object = {
    .track = (uint64_t)kind, .group = (uint64_t)number, .has_timestamp = true, .timestamp = time_ms, .size = size, .first_object = true, .end_of_group = true,
  };
  if (kind == STACKCHAN_LIVE_SOUND) return moqt_write_datagram_head(head, HEAD_ROOM, &object);
  const size_t used = moqt_write_subgroup_head(head, HEAD_ROOM, &object);
  return used + moqt_write_object_head(head + used, HEAD_ROOM - used, &object, 0);
}

void
stackchan_live_give(int kind, uint8_t *body, size_t size, uint32_t time_ms)
{
  const size_t room = room_of(kind);
  const intptr_t slot = (body - shelf_of(kind)) / (intptr_t)room;
  uint8_t head[HEAD_ROOM];
  size_t used = 0;
  bool taken = false;
  const bool fits = size && size <= room - HEAD_ROOM;
  if (fits) {
    used = write_head(head, kind, size, time_ms);
    memcpy(body - used, head, used);
  }
  STACKCHAN_ASK(NULL, live_fill(kind, slot, HEAD_ROOM - used, fits ? HEAD_ROOM + size : 0, &taken));
  if (!taken) memset(body - HEAD_ROOM, 0, room);
  wake();
}

void
stackchan_live_hear(const uint8_t *block, size_t size, uint32_t time_ms)
{
  uint8_t *body = size <= STACKCHAN_LIVE_SOUND_BYTES ? stackchan_live_take(STACKCHAN_LIVE_SOUND) : NULL;
  if (!body) return;
  memcpy(body, block, size);
  stackchan_live_give(STACKCHAN_LIVE_SOUND, body, size, time_ms);
}

void
stackchan_live_refuse_sound(int reason)
{
  STACKCHAN_ASK(NULL, live_refuse_sound(reason));
  wake();
}

const char *
stackchan_live_report(void)
{
  static char line[320];
  const char *report = "";
  size_t length = 0;
  stackchan_desk_open(NULL);
  const int raised = stackchan_logic_StackchanLogic_live_report(&report, &length);
  snprintf(line, sizeof line, "%.*s,asked:%d,stack_free:%d", (int)length, report, live_door_asked(), MULTICORE_task_stack_free(&task));
  stackchan_desk_close(raised);
  return line;
}

#if defined(PICORB_VM_MRUBY)
#include "mruby/stackchan_live.c"
#endif
