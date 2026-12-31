#include <stdio.h>

#include <mruby.h>
#include <mruby/array.h>
#include <mruby/class.h>
#include <mruby/data.h>
#include <mruby/string.h>

#define LONGEST_CONTROL 1024
#define LONGEST_OBJECT  65536
#define HEAD_ROOM       64
#define MOST_ROOM       (1 << 24)

static struct RClass *
error_class(mrb_state *mrb)
{
  return mrb_class_get_under(mrb, mrb_module_get(mrb, "MOQT"), "Error");
}

static void
check(mrb_state *mrb, int wrong)
{
  if (wrong == MOQT_TOO_LARGE) mrb_raise(mrb, error_class(mrb), "larger than the room for it");
  if (wrong == MOQT_NOT_DONE_HERE) mrb_raise(mrb, error_class(mrb), "a part of MOQT that is not implemented here");
  if (!wrong) return;
  char words[24];
  snprintf(words, sizeof words, "MOQT error 0x%x", (unsigned int)wrong);
  mrb_raise(mrb, error_class(mrb), words);
}

static uint64_t
natural(mrb_state *mrb, mrb_int value)
{
  if (value < 0) mrb_raisef(mrb, E_ARGUMENT_ERROR, "a negative number: %i", value);
  return (uint64_t)value;
}

static mrb_value
number_value(mrb_state *mrb, uint64_t value)
{
  if (value > (uint64_t)MRB_INT_MAX) mrb_raise(mrb, E_RANGE_ERROR, "a number too large for this VM");
  return mrb_int_value(mrb, (mrb_int)value);
}

static mrb_value
text_value(mrb_state *mrb, moqt_text_t text)
{
  return mrb_str_new(mrb, (const char *)text.bytes, text.size);
}

static moqt_text_t
text_of(mrb_state *mrb, mrb_value string)
{
  mrb_ensure_string_type(mrb, string);
  return (moqt_text_t){(const uint8_t *)RSTRING_PTR(string), (size_t)RSTRING_LEN(string)};
}

static mrb_value
message_room(mrb_state *mrb)
{
  return mrb_str_new(mrb, NULL, LONGEST_CONTROL);
}

static mrb_value
written(mrb_state *mrb, mrb_value room, size_t size)
{
  if (!size) mrb_raise(mrb, E_ARGUMENT_ERROR, "a message too long");
  return mrb_str_resize(mrb, room, (mrb_int)size);
}

static uint8_t *
bytes_of(mrb_value room)
{
  return (uint8_t *)RSTRING_PTR(room);
}

static mrb_value
write_setup(mrb_state *mrb, mrb_value self)
{
  mrb_value implementation;
  mrb_get_args(mrb, "S", &implementation);
  mrb_value room = message_room(mrb);
  return written(mrb, room, moqt_write_setup(bytes_of(room), LONGEST_CONTROL, text_of(mrb, implementation)));
}

static mrb_value
write_publish(mrb_state *mrb, mrb_value self)
{
  mrb_int request, track, timescale, priority, order, largest = -1;
  mrb_value space, name;
  mrb_get_args(mrb, "iASiiii|i", &request, &space, &name, &track, &timescale, &priority, &order, &largest);
  if (RARRAY_LEN(space) > MOQT_SPACE_FIELDS || priority > UINT8_MAX || (order != MOQT_ASCENDING && order != MOQT_DESCENDING)) {
    mrb_raise(mrb, E_ARGUMENT_ERROR, "out of range");
  }
  moqt_publish_t publish = {
    .request = natural(mrb, request), .track = natural(mrb, track), .name = text_of(mrb, name), .space_fields = (int)RARRAY_LEN(space),
    .timescale = natural(mrb, timescale), .priority = natural(mrb, priority), .group_order = (uint64_t)order,
    .has_largest = largest >= 0, .largest_group = largest >= 0 ? (uint64_t)largest : 0,
  };
  for (int i = 0; i < publish.space_fields; i++) publish.space[i] = text_of(mrb, RARRAY_PTR(space)[i]);
  mrb_value room = message_room(mrb);
  return written(mrb, room, moqt_write_publish(bytes_of(room), LONGEST_CONTROL, &publish));
}

static mrb_value
write_request_ok(mrb_state *mrb, mrb_value self)
{
  mrb_value room = message_room(mrb);
  return written(mrb, room, moqt_write_request_ok(bytes_of(room), LONGEST_CONTROL));
}

static mrb_value
write_end_with(mrb_state *mrb, size_t (*write)(uint8_t *, size_t, const moqt_end_t *))
{
  mrb_int code, count;
  mrb_value reason;
  mrb_get_args(mrb, "iiS", &code, &count, &reason);
  const moqt_end_t end = {.code = natural(mrb, code), .count = natural(mrb, count), .reason = text_of(mrb, reason)};
  mrb_value room = message_room(mrb);
  return written(mrb, room, write(bytes_of(room), LONGEST_CONTROL, &end));
}

static mrb_value
write_request_error(mrb_state *mrb, mrb_value self)
{
  return write_end_with(mrb, moqt_write_request_error);
}

static mrb_value
write_publish_done(mrb_state *mrb, mrb_value self)
{
  return write_end_with(mrb, moqt_write_publish_done);
}

static mrb_value
write_object(mrb_state *mrb, bool in_datagram)
{
  mrb_int track, group, timestamp;
  mrb_value body;
  uint8_t head[HEAD_ROOM];
  mrb_get_args(mrb, "iiiS", &track, &group, &timestamp, &body);
  const moqt_object_t object = {
    .track = natural(mrb, track), .group = natural(mrb, group), .timestamp = natural(mrb, timestamp), .size = (uint64_t)RSTRING_LEN(body),
    .has_timestamp = true, .first_object = true, .end_of_group = true,
  };
  size_t used = in_datagram ? moqt_write_datagram_head(head, sizeof head, &object) : moqt_write_subgroup_head(head, sizeof head, &object);
  if (!used) mrb_raise(mrb, E_ARGUMENT_ERROR, "a datagram without a body");
  if (!in_datagram) used += moqt_write_object_head(head + used, sizeof head - used, &object, 0);
  return mrb_str_append(mrb, mrb_str_new(mrb, (const char *)head, used), body);
}

static mrb_value
write_datagram(mrb_state *mrb, mrb_value self)
{
  return write_object(mrb, true);
}

static mrb_value
write_subgroup(mrb_state *mrb, mrb_value self)
{
  return write_object(mrb, false);
}

static mrb_value
object_value(mrb_state *mrb, const moqt_object_t *object, moqt_text_t payload)
{
  const mrb_value fields[] = {
    number_value(mrb, object->track), number_value(mrb, object->group), number_value(mrb, object->object),
    object->has_timestamp ? number_value(mrb, object->timestamp) : mrb_nil_value(), number_value(mrb, object->status), text_value(mrb, payload),
  };
  return mrb_ary_new_from_values(mrb, 6, fields);
}

static mrb_value
read_datagram(mrb_state *mrb, mrb_value self)
{
  mrb_value bytes;
  moqt_object_t object;
  moqt_text_t payload;
  mrb_get_args(mrb, "S", &bytes);
  check(mrb, moqt_read_datagram(RSTRING_PTR(bytes), (size_t)RSTRING_LEN(bytes), &object, &payload));
  return object_value(mrb, &object, payload);
}

static mrb_value
publish_value(mrb_state *mrb, moqt_text_t body)
{
  moqt_publish_t publish;
  check(mrb, moqt_read_publish(body, &publish));
  if (publish.unknown_mandatory) check(mrb, MOQT_NOT_DONE_HERE);
  mrb_value space = mrb_ary_new(mrb);
  for (int i = 0; i < publish.space_fields; i++) mrb_ary_push(mrb, space, text_value(mrb, publish.space[i]));
  const mrb_value fields[] = {
    mrb_fixnum_value(MOQT_PUBLISH), number_value(mrb, publish.request), space, text_value(mrb, publish.name), number_value(mrb, publish.track),
    number_value(mrb, publish.timescale), number_value(mrb, publish.priority), number_value(mrb, publish.group_order),
    publish.has_largest ? number_value(mrb, publish.largest_group) : mrb_nil_value(),
  };
  return mrb_ary_new_from_values(mrb, 9, fields);
}

static mrb_value
end_value(mrb_state *mrb, mrb_int type, const moqt_end_t *end)
{
  const mrb_value fields[] = {mrb_int_value(mrb, type), number_value(mrb, end->code), number_value(mrb, end->count), text_value(mrb, end->reason)};
  return mrb_ary_new_from_values(mrb, 4, fields);
}

static mrb_value
message_value(mrb_state *mrb, const moqt_control_t *control)
{
  const moqt_text_t body = moqt_control_body(control);
  moqt_text_t implementation;
  moqt_end_t end;
  switch (control->type) {
  case MOQT_SETUP: {
    check(mrb, moqt_read_setup(body, &implementation));
    const mrb_value fields[] = {mrb_fixnum_value(MOQT_SETUP), text_value(mrb, implementation)};
    return mrb_ary_new_from_values(mrb, 2, fields);
  }
  case MOQT_PUBLISH:
    return publish_value(mrb, body);
  case MOQT_REQUEST_OK: {
    check(mrb, moqt_read_request_ok(body));
    const mrb_value type = mrb_fixnum_value(MOQT_REQUEST_OK);
    return mrb_ary_new_from_values(mrb, 1, &type);
  }
  case MOQT_REQUEST_ERROR:
    check(mrb, moqt_read_request_error(body, &end));
    return end_value(mrb, MOQT_REQUEST_ERROR, &end);
  case MOQT_PUBLISH_DONE:
    check(mrb, moqt_read_publish_done(body, &end));
    return end_value(mrb, MOQT_PUBLISH_DONE, &end);
  }
  check(mrb, MOQT_NOT_DONE_HERE);
  return mrb_nil_value();
}

static void
reader_free(mrb_state *mrb, void *reader)
{
  mrb_free(mrb, reader);
}

static const struct mrb_data_type control_type = {"MOQT::Control", reader_free}, subgroup_type = {"MOQT::Subgroup", reader_free};

static void *
new_reader(mrb_state *mrb, mrb_value self, size_t bytes, mrb_int fallback, const struct mrb_data_type *type, mrb_int *longest)
{
  *longest = fallback;
  mrb_get_args(mrb, "|i", longest);
  if (*longest < 1 || *longest > MOST_ROOM) mrb_raisef(mrb, E_ARGUMENT_ERROR, "longest is out of range: %i", *longest);
  mrb_free(mrb, DATA_PTR(self));
  mrb_data_init(self, NULL, type);
  void *reader = mrb_malloc(mrb, bytes + (size_t)*longest);
  mrb_data_init(self, reader, type);
  return reader;
}

static void *
reader_of(mrb_state *mrb, mrb_value self, const struct mrb_data_type *type)
{
  void *reader = mrb_data_get_ptr(mrb, self, type);
  if (!reader) mrb_raise(mrb, E_ARGUMENT_ERROR, "uninitialized reader");
  return reader;
}

static mrb_value
control_initialize(mrb_state *mrb, mrb_value self)
{
  mrb_int longest;
  moqt_control_t *control = new_reader(mrb, self, sizeof *control, LONGEST_CONTROL, &control_type, &longest);
  moqt_control_open(control, control + 1, (size_t)longest);
  return self;
}

static mrb_value
control_feed(mrb_state *mrb, mrb_value self)
{
  mrb_value bytes;
  mrb_get_args(mrb, "S", &bytes);
  moqt_control_t *control = reader_of(mrb, self, &control_type);
  mrb_value messages = mrb_ary_new(mrb);
  const int arena = mrb_gc_arena_save(mrb);
  for (size_t at = 0, used; at < (size_t)RSTRING_LEN(bytes); at += used) {
    check(mrb, moqt_control_feed(control, RSTRING_PTR(bytes) + at, (size_t)RSTRING_LEN(bytes) - at, &used));
    if (control->whole) mrb_ary_push(mrb, messages, message_value(mrb, control));
    mrb_gc_arena_restore(mrb, arena);
  }
  return messages;
}

static mrb_value
subgroup_initialize(mrb_state *mrb, mrb_value self)
{
  mrb_int longest;
  moqt_subgroup_t *subgroup = new_reader(mrb, self, sizeof *subgroup, LONGEST_OBJECT, &subgroup_type, &longest);
  moqt_subgroup_open(subgroup, subgroup + 1, (size_t)longest);
  return self;
}

static mrb_value
subgroup_feed(mrb_state *mrb, mrb_value self)
{
  mrb_value bytes;
  mrb_get_args(mrb, "S", &bytes);
  moqt_subgroup_t *subgroup = reader_of(mrb, self, &subgroup_type);
  mrb_value objects = mrb_ary_new(mrb);
  const int arena = mrb_gc_arena_save(mrb);
  for (size_t at = 0, used; at < (size_t)RSTRING_LEN(bytes); at += used) {
    check(mrb, moqt_subgroup_feed(subgroup, RSTRING_PTR(bytes) + at, (size_t)RSTRING_LEN(bytes) - at, &used));
    if (subgroup->whole) {
      const moqt_text_t payload = {moqt_subgroup_payload(subgroup), (size_t)subgroup->object.size};
      mrb_ary_push(mrb, objects, object_value(mrb, &subgroup->object, payload));
    }
    mrb_gc_arena_restore(mrb, arena);
  }
  return objects;
}

static mrb_value
subgroup_finish(mrb_state *mrb, mrb_value self)
{
  check(mrb, moqt_subgroup_end(reader_of(mrb, self, &subgroup_type)));
  return mrb_nil_value();
}

void
mrb_picoruby_moqt_gem_init(mrb_state *mrb)
{
  struct RClass *m = mrb_define_module(mrb, "MOQT");
  mrb_define_class_under(mrb, m, "Error", E_STANDARD_ERROR);
  mrb_define_const(mrb, m, "SETUP", mrb_fixnum_value(MOQT_SETUP));
  mrb_define_const(mrb, m, "PUBLISH", mrb_fixnum_value(MOQT_PUBLISH));
  mrb_define_const(mrb, m, "PUBLISH_DONE", mrb_fixnum_value(MOQT_PUBLISH_DONE));
  mrb_define_const(mrb, m, "REQUEST_OK", mrb_fixnum_value(MOQT_REQUEST_OK));
  mrb_define_const(mrb, m, "REQUEST_ERROR", mrb_fixnum_value(MOQT_REQUEST_ERROR));
  mrb_define_const(mrb, m, "ASCENDING", mrb_fixnum_value(MOQT_ASCENDING));
  mrb_define_const(mrb, m, "DESCENDING", mrb_fixnum_value(MOQT_DESCENDING));
  mrb_define_module_function(mrb, m, "setup", write_setup, MRB_ARGS_REQ(1));
  mrb_define_module_function(mrb, m, "publish", write_publish, MRB_ARGS_ARG(7, 1));
  mrb_define_module_function(mrb, m, "publish_done", write_publish_done, MRB_ARGS_REQ(3));
  mrb_define_module_function(mrb, m, "request_ok", write_request_ok, MRB_ARGS_NONE());
  mrb_define_module_function(mrb, m, "request_error", write_request_error, MRB_ARGS_REQ(3));
  mrb_define_module_function(mrb, m, "datagram", write_datagram, MRB_ARGS_REQ(4));
  mrb_define_module_function(mrb, m, "subgroup", write_subgroup, MRB_ARGS_REQ(4));
  mrb_define_module_function(mrb, m, "read_datagram", read_datagram, MRB_ARGS_REQ(1));
  struct RClass *control = mrb_define_class_under(mrb, m, "Control", mrb->object_class);
  MRB_SET_INSTANCE_TT(control, MRB_TT_CDATA);
  mrb_define_method(mrb, control, "initialize", control_initialize, MRB_ARGS_OPT(1));
  mrb_define_method(mrb, control, "feed", control_feed, MRB_ARGS_REQ(1));
  struct RClass *subgroup = mrb_define_class_under(mrb, m, "Subgroup", mrb->object_class);
  MRB_SET_INSTANCE_TT(subgroup, MRB_TT_CDATA);
  mrb_define_method(mrb, subgroup, "initialize", subgroup_initialize, MRB_ARGS_OPT(1));
  mrb_define_method(mrb, subgroup, "feed", subgroup_feed, MRB_ARGS_REQ(1));
  mrb_define_method(mrb, subgroup, "finish", subgroup_finish, MRB_ARGS_NONE());
}

void
mrb_picoruby_moqt_gem_final(mrb_state *mrb)
{
}
