#include <mruby.h>
#include <mruby/array.h>
#include <mruby/class.h>
#include <mruby/data.h>
#include <mruby/string.h>

#define LONGEST 65536

static void
reader_free(mrb_state *mrb, void *reader)
{
  mrb_free(mrb, reader);
}

static const struct mrb_data_type reader_type = {"LiveChunk::Reader", reader_free};

static mrb_int
checked(mrb_state *mrb, mrb_int value, mrb_int least, mrb_int most, const char *name)
{
  if (value < least || value > most) mrb_raisef(mrb, E_ARGUMENT_ERROR, "%s is out of range: %i", name, value);
  return value;
}

static mrb_value
chunk_pack(mrb_state *mrb, mrb_value self)
{
  mrb_int kind, number, time_ms, size;
  const char *body;
  mrb_get_args(mrb, "iiis", &kind, &number, &time_ms, &body, &size);
  const live_chunk_t chunk = {
    .kind = (uint8_t)checked(mrb, kind, 1, LIVE_CHUNK_KINDS, "kind"),
    .number = (uint32_t)checked(mrb, number, 0, LIVE_CHUNK_TOP, "number"),
    .time_ms = (uint32_t)checked(mrb, time_ms, 0, LIVE_CHUNK_TOP, "time_ms"),
    .size = (uint32_t)size,
  };
  uint8_t head[LIVE_CHUNK_HEAD_BYTES];
  live_chunk_write(head, &chunk);
  mrb_value packed = mrb_str_new(mrb, (const char *)head, sizeof head);
  return mrb_str_cat(mrb, packed, body, size);
}

static mrb_value
reader_initialize(mrb_state *mrb, mrb_value self)
{
  mrb_int longest = LONGEST;
  mrb_get_args(mrb, "|i", &longest);
  checked(mrb, longest, 0, 1 << 24, "longest");
  mrb_free(mrb, DATA_PTR(self));
  mrb_data_init(self, NULL, &reader_type);
  const size_t room = LIVE_CHUNK_HEAD_BYTES + (size_t)longest;
  live_chunk_reader_t *reader = mrb_malloc(mrb, sizeof *reader + room);
  live_chunk_open(reader, reader + 1, room);
  mrb_data_init(self, reader, &reader_type);
  return self;
}

static live_chunk_reader_t *
reader_of(mrb_state *mrb, mrb_value self)
{
  live_chunk_reader_t *reader = mrb_data_get_ptr(mrb, self, &reader_type);
  if (!reader) mrb_raise(mrb, E_ARGUMENT_ERROR, "uninitialized reader");
  return reader;
}

static mrb_value
reader_feed(mrb_state *mrb, mrb_value self)
{
  const char *bytes;
  mrb_int count;
  mrb_get_args(mrb, "s", &bytes, &count);
  live_chunk_reader_t *reader = reader_of(mrb, self);
  mrb_value chunks = mrb_ary_new(mrb);
  const int arena = mrb_gc_arena_save(mrb);
  while (count > 0) {
    const size_t used = live_chunk_feed(reader, bytes, (size_t)count);
    bytes += used;
    count -= (mrb_int)used;
    if (!reader->whole) continue;
    const live_chunk_t *chunk = &reader->chunk;
    const mrb_value fields[] = {
      mrb_int_value(mrb, chunk->kind), mrb_int_value(mrb, (mrb_int)chunk->number), mrb_int_value(mrb, (mrb_int)chunk->time_ms),
      mrb_str_new(mrb, (const char *)live_chunk_body(reader), chunk->size),
    };
    mrb_ary_push(mrb, chunks, mrb_ary_new_from_values(mrb, 4, fields));
    mrb_gc_arena_restore(mrb, arena);
  }
  return chunks;
}

static int
kind_given(mrb_state *mrb)
{
  mrb_int kind;
  mrb_get_args(mrb, "i", &kind);
  return (int)checked(mrb, kind, 1, LIVE_CHUNK_KINDS, "kind") - 1;
}

static mrb_value
reader_missing(mrb_state *mrb, mrb_value self)
{
  const int kind = kind_given(mrb);
  return mrb_int_value(mrb, (mrb_int)reader_of(mrb, self)->missing[kind]);
}

static mrb_value
reader_late(mrb_state *mrb, mrb_value self)
{
  const int kind = kind_given(mrb);
  return mrb_int_value(mrb, (mrb_int)reader_of(mrb, self)->late[kind]);
}

static mrb_value
reader_skipped(mrb_state *mrb, mrb_value self)
{
  return mrb_int_value(mrb, (mrb_int)reader_of(mrb, self)->skipped);
}

void
mrb_picoruby_live_chunk_gem_init(mrb_state *mrb)
{
  struct RClass *m = mrb_define_module(mrb, "LiveChunk");
  mrb_define_const(mrb, m, "SOUND", mrb_fixnum_value(LIVE_CHUNK_SOUND));
  mrb_define_const(mrb, m, "PICTURE", mrb_fixnum_value(LIVE_CHUNK_PICTURE));
  mrb_define_module_function(mrb, m, "pack", chunk_pack, MRB_ARGS_REQ(4));
  struct RClass *reader = mrb_define_class_under(mrb, m, "Reader", mrb->object_class);
  MRB_SET_INSTANCE_TT(reader, MRB_TT_CDATA);
  mrb_define_method(mrb, reader, "initialize", reader_initialize, MRB_ARGS_OPT(1));
  mrb_define_method(mrb, reader, "feed", reader_feed, MRB_ARGS_REQ(1));
  mrb_define_method(mrb, reader, "missing", reader_missing, MRB_ARGS_REQ(1));
  mrb_define_method(mrb, reader, "late", reader_late, MRB_ARGS_REQ(1));
  mrb_define_method(mrb, reader, "skipped", reader_skipped, MRB_ARGS_NONE());
}

void
mrb_picoruby_live_chunk_gem_final(mrb_state *mrb)
{
}
