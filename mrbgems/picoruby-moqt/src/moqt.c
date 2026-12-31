#include <string.h>

#include "../include/moqt.h"

#define LONGEST_VALUE  65535
#define LONGEST_NAME   4096
#define LONGEST_REASON 1024

#define WITH_PROPERTIES 0x01

#define DATAGRAM_ENDS_GROUP  0x02
#define DATAGRAM_OBJECT_ZERO 0x04
#define DATAGRAM_NO_PRIORITY 0x08
#define DATAGRAM_STATUS      0x20
#define DATAGRAM_FLAGS       0x2F

#define SUBGROUP_FIRST_ID    0x02
#define SUBGROUP_WITH_ID     0x04
#define SUBGROUP_ID_MODE     0x06
#define SUBGROUP_ENDS_GROUP  0x08
#define SUBGROUP_FORM        0x10
#define SUBGROUP_NO_PRIORITY 0x20
#define SUBGROUP_FIRST       0x40
#define SUBGROUP_FLAGS       0x7F

#define MANDATORY_FROM 0x4000
#define MANDATORY_UPTO 0x7FFF
#define GREASE_FROM    0x9D
#define GREASE_STEP    0x7F

enum {
  OBJECT_TIMEOUT = 0x02, TOKEN = 0x03, SUBGROUP_TIMEOUT = 0x06, EXPIRES = 0x08, LARGEST = 0x09, PAUSED = 0x11,
  SUBSCRIBER_PRIORITY = 0x20, LOCATION_FILTER = 0x21, GROUP_ORDER = 0x22, FILL_PARAMETERS = 0x23, SUBSCRIBE_TRACKS_ID = 0x36,
};

typedef struct {
  uint8_t *start, *at, *end;
  bool full;
} out_t;

typedef struct {
  const uint8_t *at, *end;
} in_t;

typedef struct {
  uint64_t type, value;
  moqt_text_t text;
} pair_t;

#define TRY(asked) do { const int wrong = (asked); if (wrong) return wrong; } while (0)

static size_t
vi64_bytes(uint64_t value)
{
  size_t bytes = 1;
  while (bytes < 8 && value >> 7 * bytes) bytes++;
  return value >> 56 ? 9 : bytes;
}

size_t
moqt_write_vi64(uint8_t *to, uint64_t value)
{
  const size_t bytes = vi64_bytes(value);
  for (size_t i = bytes; i-- > 0; value >>= 8) to[i] = (uint8_t)value;
  if (bytes == 9) to[0] = 0xFF;
  else to[0] |= (uint8_t)(0xFF00 >> (bytes - 1));
  return bytes;
}

int
moqt_read_vi64(const uint8_t **at, const uint8_t *end, uint64_t *value)
{
  if (*at >= end) return MOQT_SHORT;
  size_t more = 0;
  const uint8_t first = **at;
  while (more < 8 && first & 0x80 >> more) more++;
  if ((size_t)(end - *at) <= more) return MOQT_SHORT;
  uint64_t read = more < 7 ? first & 0x7F >> more : 0;
  for (size_t i = 1; i <= more; i++) read = read << 8 | (*at)[i];
  *at += more + 1;
  *value = read;
  return 0;
}

static void
put(out_t *out, const void *bytes, size_t count)
{
  if (out->full || count > (size_t)(out->end - out->at)) {
    out->full = true;
    return;
  }
  if (count) memcpy(out->at, bytes, count);
  out->at += count;
}

static void
put_number(out_t *out, uint64_t value)
{
  uint8_t bytes[MOQT_VI64_BYTES];
  put(out, bytes, moqt_write_vi64(bytes, value));
}

static void
put_text(out_t *out, moqt_text_t text)
{
  put_number(out, text.size);
  put(out, text.bytes, text.size);
}

static void
put_type(out_t *out, uint64_t type, uint64_t *before)
{
  put_number(out, type - *before);
  *before = type;
}

static out_t
begin(uint8_t *to, size_t room)
{
  return (out_t){.start = to, .at = to, .end = to + room};
}

static size_t
size_of(const out_t *out)
{
  return out->full ? 0 : (size_t)(out->at - out->start);
}

static size_t
seal(out_t *body, uint64_t type)
{
  uint8_t head[2 * MOQT_VI64_BYTES];
  const size_t size = (size_t)(body->at - body->start);
  size_t used = moqt_write_vi64(head, type);
  used += moqt_write_vi64(head + used, size);
  if (body->full || used > (size_t)(body->end - body->at)) return 0;
  memmove(body->start + used, body->start, size);
  memcpy(body->start, head, used);
  return used + size;
}

size_t
moqt_write_setup(uint8_t *to, size_t room, moqt_text_t implementation)
{
  out_t body = begin(to, room);
  uint64_t before = 0;
  if (implementation.size) {
    put_type(&body, MOQT_SETUP_IMPLEMENTATION, &before);
    put_text(&body, implementation);
  }
  return seal(&body, MOQT_SETUP);
}

static void
put_property(out_t *out, uint64_t type, uint64_t value, uint64_t *before)
{
  put_type(out, type, before);
  put_number(out, value);
}

size_t
moqt_write_publish(uint8_t *to, size_t room, const moqt_publish_t *publish)
{
  out_t body = begin(to, room);
  uint64_t parameter = 0, property = 0;
  put_number(&body, publish->request);
  put_number(&body, (uint64_t)publish->space_fields);
  for (int i = 0; i < publish->space_fields; i++) put_text(&body, publish->space[i]);
  put_text(&body, publish->name);
  put_number(&body, publish->track);
  put_number(&body, publish->has_largest);
  if (publish->has_largest) {
    put_type(&body, LARGEST, &parameter);
    put_number(&body, publish->largest_group);
    put_number(&body, publish->largest_object);
  }
  if (publish->timescale) put_property(&body, MOQT_PROPERTY_TIMESCALE, publish->timescale, &property);
  put_property(&body, MOQT_PROPERTY_DEFAULT_PRIORITY, publish->priority, &property);
  put_property(&body, MOQT_PROPERTY_DEFAULT_GROUP_ORDER, publish->group_order, &property);
  return seal(&body, MOQT_PUBLISH);
}

size_t
moqt_write_request_ok(uint8_t *to, size_t room)
{
  out_t body = begin(to, room);
  put_number(&body, 0);
  return seal(&body, MOQT_REQUEST_OK);
}

static size_t
write_end(uint8_t *to, size_t room, const moqt_end_t *end, uint64_t type)
{
  out_t body = begin(to, room);
  if (end->reason.size > LONGEST_REASON) return 0;
  put_number(&body, end->code);
  put_number(&body, end->count);
  put_text(&body, end->reason);
  return seal(&body, type);
}

size_t
moqt_write_request_error(uint8_t *to, size_t room, const moqt_end_t *error)
{
  return write_end(to, room, error, MOQT_REQUEST_ERROR);
}

size_t
moqt_write_publish_done(uint8_t *to, size_t room, const moqt_end_t *done)
{
  return write_end(to, room, done, MOQT_PUBLISH_DONE);
}

static void
put_object_properties(out_t *out, const moqt_object_t *object)
{
  uint8_t bytes[4 * MOQT_VI64_BYTES];
  out_t properties = begin(bytes, sizeof bytes);
  uint64_t before = 0;
  if (object->has_timescale) put_property(&properties, MOQT_PROPERTY_TIMESCALE, object->timescale, &before);
  if (object->has_timestamp) put_property(&properties, MOQT_PROPERTY_TIMESTAMP, object->timestamp, &before);
  put_text(out, (moqt_text_t){bytes, size_of(&properties)});
}

static bool
has_properties(const moqt_object_t *object)
{
  return object->has_timescale || object->has_timestamp;
}

size_t
moqt_write_datagram_head(uint8_t *to, size_t room, const moqt_object_t *object)
{
  out_t out = begin(to, room);
  const bool status = !object->size;
  if (status ? object->end_of_group : object->status != MOQT_NORMAL) return 0;
  if (object->status != MOQT_NORMAL && has_properties(object)) return 0;
  put_number(&out, (has_properties(object) ? WITH_PROPERTIES : 0) | (object->end_of_group ? DATAGRAM_ENDS_GROUP : 0) |
                     (object->object ? 0 : DATAGRAM_OBJECT_ZERO) | (object->has_priority ? 0 : DATAGRAM_NO_PRIORITY) |
                     (status ? DATAGRAM_STATUS : 0));
  put_number(&out, object->track);
  put_number(&out, object->group);
  if (object->object) put_number(&out, object->object);
  if (object->has_priority) put(&out, &object->priority, 1);
  if (has_properties(object)) put_object_properties(&out, object);
  if (status) put_number(&out, object->status);
  return size_of(&out);
}

size_t
moqt_write_subgroup_head(uint8_t *to, size_t room, const moqt_object_t *object)
{
  out_t out = begin(to, room);
  put_number(&out, SUBGROUP_FORM | (has_properties(object) ? WITH_PROPERTIES : 0) | (object->subgroup ? SUBGROUP_WITH_ID : 0) |
                     (object->end_of_group ? SUBGROUP_ENDS_GROUP : 0) | (object->has_priority ? 0 : SUBGROUP_NO_PRIORITY) |
                     (object->first_object ? SUBGROUP_FIRST : 0));
  put_number(&out, object->track);
  put_number(&out, object->group);
  if (object->subgroup) put_number(&out, object->subgroup);
  if (object->has_priority) put(&out, &object->priority, 1);
  return size_of(&out);
}

size_t
moqt_write_object_head(uint8_t *to, size_t room, const moqt_object_t *object, uint64_t delta)
{
  out_t out = begin(to, room);
  if (object->status != MOQT_NORMAL && (object->size || has_properties(object))) return 0;
  put_number(&out, delta);
  if (has_properties(object)) put_object_properties(&out, object);
  put_number(&out, object->size);
  if (!object->size) put_number(&out, object->status);
  return size_of(&out);
}

static int
number(in_t *in, uint64_t *value)
{
  return moqt_read_vi64(&in->at, in->end, value);
}

static int
octet(in_t *in, uint8_t *value)
{
  if (in->at >= in->end) return MOQT_SHORT;
  *value = *in->at++;
  return 0;
}

static int
text(in_t *in, uint64_t longest, moqt_text_t *value)
{
  uint64_t size = 0;
  TRY(number(in, &size));
  if (size > longest) return MOQT_FIELD_LENGTH_EXCEEDED;
  if (size > (uint64_t)(in->end - in->at)) return MOQT_SHORT;
  *value = (moqt_text_t){in->at, (size_t)size};
  in->at += size;
  return 0;
}

static int
type_after(in_t *in, uint64_t *type)
{
  uint64_t delta = 0;
  TRY(number(in, &delta));
  if (delta > UINT64_MAX - *type) return MOQT_DELTA_ENCODING_OVERFLOW;
  *type += delta;
  return 0;
}

static int
pair(in_t *in, pair_t *pair)
{
  TRY(type_after(in, &pair->type));
  return pair->type % 2 ? text(in, LONGEST_VALUE, &pair->text) : number(in, &pair->value);
}

static int
instead_of_short(int wrong, int code)
{
  return wrong == MOQT_SHORT ? code : wrong;
}

static in_t
inside(moqt_text_t body)
{
  return (in_t){body.bytes, body.bytes + body.size};
}

static bool
is_mandatory(uint64_t type)
{
  return type >= MANDATORY_FROM && type <= MANDATORY_UPTO && (type - GREASE_FROM) % GREASE_STEP != 0;
}

void
moqt_control_open(moqt_control_t *control, void *room, size_t bytes)
{
  *control = (moqt_control_t){.room = room, .longest = bytes};
}

moqt_text_t
moqt_control_body(const moqt_control_t *control)
{
  return (moqt_text_t){control->room + control->head, (size_t)control->size};
}

static int
control_head(moqt_control_t *control)
{
  in_t in = {control->room, control->room + control->have};
  TRY(number(&in, &control->type));
  TRY(number(&in, &control->size));
  control->head = (size_t)(in.at - control->room);
  return control->size > control->longest - control->head ? MOQT_TOO_LARGE : 0;
}

static size_t
take(uint8_t *room, size_t *have, size_t upto, const uint8_t *from, size_t count)
{
  const size_t missing = upto - *have;
  const size_t taken = missing < count ? missing : count;
  if (taken) memcpy(room + *have, from, taken);
  *have += taken;
  return taken;
}

int
moqt_control_feed(moqt_control_t *control, const void *bytes, size_t count, size_t *used)
{
  const uint8_t *from = bytes;
  *used = 0;
  if (control->whole) control->have = control->head = 0;
  control->whole = false;
  while (!control->head) {
    if (*used == count) return 0;
    if (control->have == control->longest) return MOQT_TOO_LARGE;
    control->room[control->have++] = from[(*used)++];
    const int wrong = control_head(control);
    if (wrong && wrong != MOQT_SHORT) return wrong;
  }
  const size_t end = control->head + (size_t)control->size;
  *used += take(control->room, &control->have, end, from + *used, count - *used);
  control->whole = control->have == end;
  return 0;
}

int
moqt_read_setup(moqt_text_t body, moqt_text_t *implementation)
{
  in_t in = inside(body);
  pair_t option = {0};
  *implementation = (moqt_text_t){0};
  while (in.at < in.end) {
    TRY(instead_of_short(pair(&in, &option), MOQT_MALFORMED_MESSAGE));
    if (option.type == MOQT_SETUP_IMPLEMENTATION) *implementation = option.text;
  }
  return 0;
}

static int
skip_parameter(in_t *in, uint64_t type, moqt_publish_t *publish)
{
  uint64_t value = 0;
  uint8_t small = 0;
  moqt_text_t token;
  switch (type) {
  case OBJECT_TIMEOUT: case SUBGROUP_TIMEOUT: case EXPIRES: case SUBSCRIBE_TRACKS_ID:
    return number(in, &value);
  case TOKEN:
    return text(in, LONGEST_VALUE, &token);
  case LARGEST:
    publish->has_largest = true;
    TRY(number(in, &publish->largest_group));
    return number(in, &publish->largest_object);
  case PAUSED:
    TRY(octet(in, &small));
    return small > 1 ? MOQT_INVALID_PARAMETER : 0;
  case SUBSCRIBER_PRIORITY:
    return octet(in, &small);
  case GROUP_ORDER:
    TRY(octet(in, &small));
    return small == MOQT_ASCENDING || small == MOQT_DESCENDING ? 0 : MOQT_INVALID_PARAMETER;
  case LOCATION_FILTER: case FILL_PARAMETERS:
    return MOQT_NOT_DONE_HERE;
  }
  return MOQT_INVALID_PARAMETER;
}

static int
name_of(in_t *in, moqt_publish_t *publish)
{
  uint64_t fields = 0, size = 0;
  TRY(number(in, &fields));
  if (fields > MOQT_SPACE_FIELDS) return MOQT_INVALID_TRACK_NAMESPACE;
  publish->space_fields = (int)fields;
  for (int i = 0; i < publish->space_fields; i++) {
    TRY(text(in, LONGEST_NAME, &publish->space[i]));
    if (!publish->space[i].size) return MOQT_INVALID_TRACK_NAMESPACE;
    size += publish->space[i].size;
  }
  TRY(text(in, LONGEST_NAME, &publish->name));
  return size + publish->name.size > LONGEST_NAME ? MOQT_FIELD_LENGTH_EXCEEDED : 0;
}

static int
publish_fields(in_t *in, moqt_publish_t *publish)
{
  uint64_t parameters = 0, type = 0;
  pair_t property = {0};
  TRY(number(in, &publish->request));
  TRY(name_of(in, publish));
  TRY(number(in, &publish->track));
  TRY(number(in, &parameters));
  for (uint64_t i = 0; i < parameters; i++) {
    const uint64_t before = type;
    TRY(type_after(in, &type));
    if (i && type == before && type != TOKEN) return MOQT_INVALID_PARAMETER;
    TRY(skip_parameter(in, type, publish));
  }
  while (in->at < in->end) {
    TRY(pair(in, &property));
    if (property.type == MOQT_PROPERTY_TIMESCALE) publish->timescale = property.value;
    if (property.type == MOQT_PROPERTY_DEFAULT_PRIORITY) publish->priority = property.value;
    if (property.type == MOQT_PROPERTY_DEFAULT_GROUP_ORDER) publish->group_order = property.value;
    if (is_mandatory(property.type)) publish->unknown_mandatory = property.type;
  }
  if (publish->priority > UINT8_MAX) return MOQT_MALFORMED_KEY_VALUE;
  return publish->group_order == MOQT_ASCENDING || publish->group_order == MOQT_DESCENDING ? 0 : MOQT_MALFORMED_KEY_VALUE;
}

int
moqt_read_publish(moqt_text_t body, moqt_publish_t *publish)
{
  in_t in = inside(body);
  *publish = (moqt_publish_t){.priority = 128, .group_order = MOQT_ASCENDING};
  return instead_of_short(publish_fields(&in, publish), MOQT_MALFORMED_MESSAGE);
}

static int
request_ok_fields(in_t *in)
{
  uint64_t parameters = 0, type = 0, expires = 0;
  TRY(number(in, &parameters));
  for (uint64_t i = 0; i < parameters; i++) {
    TRY(type_after(in, &type));
    if (i || type != EXPIRES) return MOQT_INVALID_PARAMETER;
    TRY(number(in, &expires));
  }
  return in->at < in->end ? MOQT_INVALID_FIELD : 0;
}

int
moqt_read_request_ok(moqt_text_t body)
{
  in_t in = inside(body);
  return instead_of_short(request_ok_fields(&in), MOQT_MALFORMED_MESSAGE);
}

static int
end_fields(in_t *in, moqt_end_t *end)
{
  TRY(number(in, &end->code));
  TRY(number(in, &end->count));
  return text(in, LONGEST_REASON, &end->reason);
}

int
moqt_read_request_error(moqt_text_t body, moqt_end_t *error)
{
  in_t in = inside(body);
  pair_t detail = {0};
  TRY(instead_of_short(end_fields(&in, error), MOQT_MALFORMED_MESSAGE));
  while (in.at < in.end) TRY(instead_of_short(pair(&in, &detail), MOQT_MALFORMED_MESSAGE));
  return 0;
}

int
moqt_read_publish_done(moqt_text_t body, moqt_end_t *done)
{
  in_t in = inside(body);
  TRY(instead_of_short(end_fields(&in, done), MOQT_MALFORMED_MESSAGE));
  return in.at < in.end ? MOQT_MALFORMED_MESSAGE : 0;
}

static int
object_properties(moqt_text_t body, moqt_object_t *object)
{
  in_t in = inside(body);
  pair_t property = {0};
  while (in.at < in.end) {
    TRY(instead_of_short(pair(&in, &property), MOQT_MALFORMED_OBJECT));
    if (is_mandatory(property.type)) return MOQT_MALFORMED_OBJECT;
    if (property.type == MOQT_PROPERTY_TIMESTAMP) {
      if (object->has_timestamp) return MOQT_MALFORMED_OBJECT;
      object->has_timestamp = true;
      object->timestamp = property.value;
    }
    if (property.type == MOQT_PROPERTY_TIMESCALE) {
      if (object->has_timescale) return MOQT_MALFORMED_OBJECT;
      object->has_timescale = true;
      object->timescale = property.value;
    }
  }
  return 0;
}

static int
status_of(in_t *in, moqt_object_t *object, bool with_properties)
{
  TRY(number(in, &object->status));
  if (object->status == MOQT_NORMAL) return 0;
  const bool known = object->status == MOQT_END_OF_GROUP || object->status == MOQT_END_OF_TRACK;
  return known && !with_properties ? 0 : MOQT_INVALID_OBJECT_STATUS;
}

static int
datagram_fields(in_t *in, moqt_object_t *object)
{
  uint64_t flags = 0;
  moqt_text_t properties = {0};
  TRY(number(in, &flags));
  if (flags & ~(uint64_t)DATAGRAM_FLAGS || (flags & DATAGRAM_STATUS && flags & DATAGRAM_ENDS_GROUP)) return MOQT_INVALID_STREAM_HEADER;
  object->end_of_group = flags & DATAGRAM_ENDS_GROUP;
  object->has_priority = !(flags & DATAGRAM_NO_PRIORITY);
  TRY(number(in, &object->track));
  TRY(number(in, &object->group));
  if (!(flags & DATAGRAM_OBJECT_ZERO)) TRY(number(in, &object->object));
  if (object->has_priority) TRY(octet(in, &object->priority));
  if (flags & WITH_PROPERTIES) {
    TRY(text(in, LONGEST_VALUE, &properties));
    if (!properties.size) return MOQT_MALFORMED_OBJECT;
    TRY(object_properties(properties, object));
  }
  if (!(flags & DATAGRAM_STATUS)) return 0;
  TRY(status_of(in, object, properties.size > 0));
  return in->at < in->end ? MOQT_MALFORMED_OBJECT : 0;
}

int
moqt_read_datagram(const void *bytes, size_t count, moqt_object_t *object, moqt_text_t *payload)
{
  in_t in = inside((moqt_text_t){bytes, count});
  *object = (moqt_object_t){0};
  TRY(instead_of_short(datagram_fields(&in, object), MOQT_MALFORMED_OBJECT));
  object->size = (uint64_t)(in.end - in.at);
  *payload = (moqt_text_t){in.at, (size_t)object->size};
  return 0;
}

void
moqt_subgroup_open(moqt_subgroup_t *subgroup, void *room, size_t bytes)
{
  *subgroup = (moqt_subgroup_t){.room = room, .longest = bytes};
}

const uint8_t *
moqt_subgroup_payload(const moqt_subgroup_t *subgroup)
{
  return subgroup->room + subgroup->head;
}

static int
subgroup_head(moqt_subgroup_t *subgroup)
{
  in_t in = {subgroup->room, subgroup->room + subgroup->have};
  moqt_object_t *object = &subgroup->object;
  uint64_t flags = 0;
  TRY(number(&in, &flags));
  if (flags & ~(uint64_t)SUBGROUP_FLAGS || !(flags & SUBGROUP_FORM) || (flags & SUBGROUP_ID_MODE) == SUBGROUP_ID_MODE) return MOQT_INVALID_STREAM_HEADER;
  TRY(number(&in, &object->track));
  TRY(number(&in, &object->group));
  if (flags & SUBGROUP_WITH_ID) TRY(number(&in, &object->subgroup));
  object->has_priority = !(flags & SUBGROUP_NO_PRIORITY);
  if (object->has_priority) TRY(octet(&in, &object->priority));
  object->end_of_group = flags & SUBGROUP_ENDS_GROUP;
  object->first_object = flags & SUBGROUP_FIRST;
  subgroup->flags = (uint8_t)flags;
  subgroup->begun = true;
  subgroup->have = 0;
  return 0;
}

static int
object_head(moqt_subgroup_t *subgroup)
{
  in_t in = {subgroup->room, subgroup->room + subgroup->have};
  moqt_object_t object = subgroup->object;
  uint64_t delta = 0;
  moqt_text_t properties = {0};
  TRY(number(&in, &delta));
  if (subgroup->flags & WITH_PROPERTIES) TRY(text(&in, LONGEST_VALUE, &properties));
  TRY(number(&in, &object.size));
  object.status = MOQT_NORMAL;
  if (!object.size) TRY(status_of(&in, &object, properties.size > 0));
  object.has_timestamp = object.has_timescale = false;
  TRY(object_properties(properties, &object));
  if (subgroup->first_read) {
    if (delta == UINT64_MAX || object.object > UINT64_MAX - 1 - delta) return MOQT_DELTA_ENCODING_OVERFLOW;
    object.object += delta + 1;
  } else {
    object.object = delta;
    if (subgroup->flags & SUBGROUP_FIRST_ID) object.subgroup = delta;
  }
  if (subgroup->ended) return MOQT_MALFORMED_OBJECT;
  subgroup->head = (size_t)(in.at - subgroup->room);
  if (object.size > subgroup->longest - subgroup->head) return MOQT_TOO_LARGE;
  subgroup->object = object;
  subgroup->first_read = true;
  subgroup->ended = object.status != MOQT_NORMAL;
  return 0;
}

int
moqt_subgroup_feed(moqt_subgroup_t *subgroup, const void *bytes, size_t count, size_t *used)
{
  const uint8_t *from = bytes;
  *used = 0;
  if (subgroup->whole) subgroup->have = subgroup->head = 0;
  subgroup->whole = false;
  while (!subgroup->head) {
    if (*used == count) return 0;
    if (subgroup->have == subgroup->longest) return MOQT_TOO_LARGE;
    subgroup->room[subgroup->have++] = from[(*used)++];
    const int wrong = subgroup->begun ? object_head(subgroup) : subgroup_head(subgroup);
    if (wrong && wrong != MOQT_SHORT) return wrong;
  }
  const size_t end = subgroup->head + (size_t)subgroup->object.size;
  *used += take(subgroup->room, &subgroup->have, end, from + *used, count - *used);
  subgroup->whole = subgroup->have == end;
  return 0;
}

int
moqt_subgroup_end(const moqt_subgroup_t *subgroup)
{
  return subgroup->begun && (subgroup->whole || !subgroup->have) ? 0 : MOQT_TRUNCATED_OBJECT;
}

#if defined(PICORB_VM_MRUBY)
#include "mruby/moqt.c"
#endif
