#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "../../mrbgems/picoruby-moqt/include/moqt.h"

#define ROOM  20000
#define WORDS 40
#define FILL  0x5a

static uint8_t out[ROOM], room[ROOM], in[ROOM];
static char *words[WORDS];
static int count;
static bool any_payload;

static uint64_t number(int at) { return at < count ? strtoull(words[at], NULL, 10) : 0; }
static bool given(int at) { return at < count && words[at][0] != '-'; }

static moqt_text_t
rest(int at)
{
  static char text[ROOM];
  text[0] = 0;
  for (int i = at; i < count; i++) snprintf(text + strlen(text), sizeof text - strlen(text), "%s%s", i > at ? " " : "", words[i]);
  return (moqt_text_t){(const uint8_t *)text, strlen(text)};
}

static moqt_object_t
object_from(int at)
{
  return (moqt_object_t){
    .has_priority = given(at), .priority = (uint8_t)(given(at) ? number(at) : 0), .has_timescale = given(at + 1), .timescale = number(at + 1),
    .has_timestamp = given(at + 2), .timestamp = number(at + 2), .end_of_group = number(at + 3),
  };
}

static size_t
fill(size_t used, uint64_t size)
{
  memset(out + used, FILL, size);
  return used + size;
}

static size_t
write_subgroup(void)
{
  moqt_object_t object = object_from(4);
  object.track = number(1);
  object.group = number(2);
  object.subgroup = number(3);
  object.first_object = number(8);
  size_t used = moqt_write_subgroup_head(out, ROOM, &object);
  for (int at = 9; at < count; at += 3) {
    const uint64_t delta = at == 9 ? number(at) : number(at) - number(at - 3) - 1;
    object.status = number(at + 1);
    object.size = number(at + 2);
    used += moqt_write_object_head(out + used, ROOM - used, &object, delta);
    used = fill(used, object.size);
  }
  return used;
}

static size_t
write_datagram(void)
{
  moqt_object_t object = object_from(4);
  object.track = number(1);
  object.group = number(2);
  object.object = number(3);
  object.status = number(8);
  object.size = number(9);
  const size_t used = moqt_write_datagram_head(out, ROOM, &object);
  return used ? fill(used, object.size) : 0;
}

static size_t
write_publish(void)
{
  const moqt_text_t name = {(const uint8_t *)words[3], strlen(words[3])};
  const moqt_publish_t publish = {
    .request = number(1), .track = number(2), .name = name, .timescale = number(4), .priority = number(5), .group_order = number(6),
    .space = {{(const uint8_t *)"stackchan", 9}, {(const uint8_t *)"live", 4}}, .space_fields = 2,
    .has_largest = count > 7, .largest_group = number(7), .largest_object = number(8),
  };
  return moqt_write_publish(out, ROOM, &publish);
}

static size_t
write_it(void)
{
  const moqt_end_t end = {.code = number(1), .count = number(2), .reason = rest(3)};
  if (!strcmp(words[0], "vi64")) return moqt_write_vi64(out, number(1));
  if (!strcmp(words[0], "setup")) return moqt_write_setup(out, ROOM, rest(1));
  if (!strcmp(words[0], "publish")) return write_publish();
  if (!strcmp(words[0], "request_ok")) return moqt_write_request_ok(out, ROOM);
  if (!strcmp(words[0], "request_error")) return moqt_write_request_error(out, ROOM, &end);
  if (!strcmp(words[0], "publish_done")) return moqt_write_publish_done(out, ROOM, &end);
  if (!strcmp(words[0], "datagram")) return write_datagram();
  return write_subgroup();
}

static void
say_optional(bool has, uint64_t value)
{
  if (has) printf(" %" PRIu64, value);
  else printf(" -1");
}

static void
say_text(moqt_text_t text)
{
  if (text.size && !any_payload) printf(" %.*s", (int)text.size, (const char *)text.bytes);
}

static void
say_flags(const moqt_object_t *object)
{
  say_optional(object->has_priority, object->priority);
  say_optional(object->has_timescale, object->timescale);
  say_optional(object->has_timestamp, object->timestamp);
  printf(" %d", object->end_of_group);
}

static void
check_fill(const uint8_t *bytes, uint64_t size)
{
  for (uint64_t i = 0; i < size; i++) if (bytes[i] != FILL && !any_payload) exit(5);
}

static int
say_message(const moqt_control_t *control)
{
  const moqt_text_t body = moqt_control_body(control);
  moqt_text_t implementation;
  moqt_publish_t publish;
  moqt_end_t end;
  int wrong = MOQT_NOT_DONE_HERE;
  if (control->type == MOQT_SETUP && !(wrong = moqt_read_setup(body, &implementation))) {
    printf("setup");
    say_text(implementation);
  }
  if (control->type == MOQT_REQUEST_OK && !(wrong = moqt_read_request_ok(body))) printf("request_ok");
  if (control->type == MOQT_REQUEST_ERROR && !(wrong = moqt_read_request_error(body, &end))) printf("request_error %" PRIu64 " %" PRIu64, end.code, end.count);
  if (control->type == MOQT_PUBLISH_DONE && !(wrong = moqt_read_publish_done(body, &end))) printf("publish_done %" PRIu64 " %" PRIu64, end.code, end.count);
  if (!wrong && (control->type == MOQT_REQUEST_ERROR || control->type == MOQT_PUBLISH_DONE)) say_text(end.reason);
  if (control->type == MOQT_PUBLISH && !(wrong = moqt_read_publish(body, &publish))) {
    printf("publish %" PRIu64 " %" PRIu64, publish.request, publish.track);
    say_text(publish.name);
    printf(" %" PRIu64 " %" PRIu64 " %" PRIu64, publish.timescale, publish.priority, publish.group_order);
    if (publish.has_largest) printf(" %" PRIu64 " %" PRIu64, publish.largest_group, publish.largest_object);
    if (publish.unknown_mandatory) printf(" mandatory %" PRIu64, publish.unknown_mandatory);
    if (!any_payload && (publish.space_fields != 2 || memcmp(publish.space[0].bytes, "stackchan", 9) || memcmp(publish.space[1].bytes, "live", 4))) exit(6);
  }
  return wrong;
}

static int
read_control(size_t size, size_t step)
{
  moqt_control_t control;
  moqt_control_open(&control, room, 1024);
  for (size_t at = 0, used; at < size; at += used) {
    const int wrong = moqt_control_feed(&control, in + at, size - at < step ? size - at : step, &used);
    if (wrong) return wrong;
    if (control.whole) {
      const int unread = say_message(&control);
      if (unread) return unread;
    }
  }
  return control.whole ? 0 : MOQT_SHORT;
}

static int
read_subgroup(size_t size, size_t step)
{
  moqt_subgroup_t subgroup;
  bool first = true;
  moqt_subgroup_open(&subgroup, room, sizeof room);
  for (size_t at = 0, used; at < size; at += used) {
    const int wrong = moqt_subgroup_feed(&subgroup, in + at, size - at < step ? size - at : step, &used);
    const moqt_object_t *object = &subgroup.object;
    if (wrong) return wrong;
    if (!subgroup.whole) continue;
    if (first) {
      printf("subgroup %" PRIu64 " %" PRIu64 " %" PRIu64, object->track, object->group, object->subgroup);
      say_flags(object);
      printf(" %d", object->first_object);
    }
    first = false;
    printf(" %" PRIu64 " %" PRIu64 " %" PRIu64, object->object, object->status, object->size);
    check_fill(moqt_subgroup_payload(&subgroup), object->size);
  }
  return moqt_subgroup_end(&subgroup);
}

static int
read_datagram(size_t size)
{
  moqt_object_t object;
  moqt_text_t payload;
  uint8_t *exact = malloc(size);
  memcpy(exact, in, size);
  const int wrong = moqt_read_datagram(exact, size, &object, &payload);
  if (!wrong) {
    printf("datagram %" PRIu64 " %" PRIu64 " %" PRIu64, object.track, object.group, object.object);
    say_flags(&object);
    printf(" %" PRIu64 " %" PRIu64, object.status, object.size);
    check_fill(payload.bytes, object.size);
  }
  free(exact);
  return wrong;
}

static int
read_it(const char *kind, const char *hex, size_t step)
{
  const size_t size = strlen(hex) / 2;
  for (size_t i = 0; i < size; i++) sscanf(hex + 2 * i, "%2hhx", &in[i]);
  if (!strcmp(kind, "vi64")) {
    const uint8_t *at = in;
    uint64_t value = 0;
    const int wrong = moqt_read_vi64(&at, in + size, &value);
    if (!wrong) printf("vi64 %" PRIu64 "%s", value, at == in + size ? "" : " and more");
    return wrong;
  }
  if (!strcmp(kind, "datagram")) return read_datagram(size);
  return strcmp(kind, "subgroup") ? read_control(size, step) : read_subgroup(size, step);
}

int
main(void)
{
  static char line[3 * ROOM];
  while (fgets(line, sizeof line, stdin)) {
    count = 0;
    line[strcspn(line, "\n")] = 0;
    for (char *word = strtok(line, " "); word && count < WORDS; word = strtok(NULL, " ")) words[count++] = word;
    if (!strcmp(words[0], "any")) {
      any_payload = true;
    } else if (!strcmp(words[0], "read")) {
      const int wrong = read_it(words[1], count > 3 ? words[3] : "", (size_t)number(2));
      printf(wrong == MOQT_SHORT ? "short" : wrong ? "wrong 0x%x" : "", wrong);
    } else {
      const size_t size = write_it();
      for (size_t i = 0; i < size; i++) printf("%02x", out[i]);
    }
    printf("\n");
  }
  return 0;
}
