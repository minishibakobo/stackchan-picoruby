#include <mruby.h>
#include <mruby/array.h>
#include <mruby/string.h>

#define HEAD_ROOM 9

static uint32_t
checked(mrb_state *mrb, mrb_int value, mrb_int most, const char *name)
{
  if (value < 0 || value > most) mrb_raisef(mrb, E_ARGUMENT_ERROR, "%s is out of range: %i", name, value);
  return (uint32_t)value;
}

static mrb_value
packet(mrb_state *mrb, const sdu_t *sdu)
{
  uint8_t head[HEAD_ROOM];
  mrb_value made = mrb_str_new(mrb, (const char *)head, sdu_streams_write_head(head, sdu));
  return sdu->size ? mrb_str_cat(mrb, made, (const char *)sdu->bytes, sdu->size) : made;
}

static mrb_value
pack_datagram(mrb_state *mrb, mrb_value self)
{
  const char *bytes;
  mrb_int size;
  mrb_get_args(mrb, "s", &bytes, &size);
  return packet(mrb, &(sdu_t){.kind = SDU_DATAGRAM, .bytes = (const uint8_t *)bytes, .size = (size_t)size});
}

static mrb_value
pack_stream(mrb_state *mrb, mrb_value self)
{
  const char *bytes;
  mrb_int stream, size;
  mrb_bool last = FALSE;
  mrb_get_args(mrb, "is|b", &stream, &bytes, &size, &last);
  return packet(mrb, &(sdu_t){.kind = last ? SDU_LAST : SDU_STREAM, .stream = checked(mrb, stream, SDU_STREAMS_TOP, "stream"),
                              .bytes = (const uint8_t *)bytes, .size = (size_t)size});
}

static mrb_value
pack_code(mrb_state *mrb, uint8_t kind)
{
  mrb_int stream, code;
  mrb_get_args(mrb, "ii", &stream, &code);
  return packet(mrb, &(sdu_t){.kind = kind, .stream = checked(mrb, stream, SDU_STREAMS_TOP, "stream"), .code = checked(mrb, code, SDU_STREAMS_TOP, "code")});
}

static mrb_value
pack_reset(mrb_state *mrb, mrb_value self)
{
  return pack_code(mrb, SDU_RESET);
}

static mrb_value
pack_stop(mrb_state *mrb, mrb_value self)
{
  return pack_code(mrb, SDU_STOP);
}

static mrb_value
pack_close(mrb_state *mrb, mrb_value self)
{
  mrb_int code;
  mrb_get_args(mrb, "i", &code);
  return packet(mrb, &(sdu_t){.kind = SDU_CLOSE, .code = checked(mrb, code, SDU_STREAMS_TOP, "code")});
}

static mrb_value
unpack(mrb_state *mrb, mrb_value self)
{
  const char *bytes;
  mrb_int count;
  sdu_t sdu;
  mrb_get_args(mrb, "s", &bytes, &count);
  if (!sdu_streams_read(bytes, (size_t)count, &sdu)) return mrb_nil_value();
  const mrb_value fields[] = {
    mrb_fixnum_value(sdu.kind), mrb_int_value(mrb, (mrb_int)sdu.stream),
    sdu.kind >= SDU_RESET ? mrb_int_value(mrb, (mrb_int)sdu.code) : mrb_str_new(mrb, (const char *)sdu.bytes, sdu.size),
  };
  return mrb_ary_new_from_values(mrb, 3, fields);
}

void
mrb_picoruby_sdu_streams_gem_init(mrb_state *mrb)
{
  struct RClass *m = mrb_define_module(mrb, "SduStreams");
  mrb_define_const(mrb, m, "DATAGRAM", mrb_fixnum_value(SDU_DATAGRAM));
  mrb_define_const(mrb, m, "STREAM", mrb_fixnum_value(SDU_STREAM));
  mrb_define_const(mrb, m, "LAST", mrb_fixnum_value(SDU_LAST));
  mrb_define_const(mrb, m, "RESET", mrb_fixnum_value(SDU_RESET));
  mrb_define_const(mrb, m, "STOP", mrb_fixnum_value(SDU_STOP));
  mrb_define_const(mrb, m, "CLOSE", mrb_fixnum_value(SDU_CLOSE));
  mrb_define_module_function(mrb, m, "datagram", pack_datagram, MRB_ARGS_REQ(1));
  mrb_define_module_function(mrb, m, "stream", pack_stream, MRB_ARGS_ARG(2, 1));
  mrb_define_module_function(mrb, m, "reset", pack_reset, MRB_ARGS_REQ(2));
  mrb_define_module_function(mrb, m, "stop", pack_stop, MRB_ARGS_REQ(2));
  mrb_define_module_function(mrb, m, "close", pack_close, MRB_ARGS_REQ(1));
  mrb_define_module_function(mrb, m, "unpack", unpack, MRB_ARGS_REQ(1));
}

void
mrb_picoruby_sdu_streams_gem_final(mrb_state *mrb)
{
}
