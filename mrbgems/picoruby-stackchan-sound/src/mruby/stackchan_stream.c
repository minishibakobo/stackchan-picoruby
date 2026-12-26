#include <mruby.h>
#include <mruby/string.h>

static mrb_value
stream_open(mrb_state *mrb, mrb_value self)
{
  return mrb_bool_value(stackchan_stream_open());
}

static mrb_value
stream_push(mrb_state *mrb, mrb_value self)
{
  const char *bytes;
  mrb_int size;
  mrb_get_args(mrb, "s", &bytes, &size);
  return mrb_int_value(mrb, stackchan_stream_push((const uint8_t *)bytes, (int)size));
}

static mrb_value
stream_finish(mrb_state *mrb, mrb_value self)
{
  return mrb_bool_value(stackchan_stream_finish());
}

static mrb_value
stream_stop(mrb_state *mrb, mrb_value self)
{
  return mrb_bool_value(stackchan_stream_stop());
}

static mrb_value
stream_playing(mrb_state *mrb, mrb_value self)
{
  return mrb_bool_value(stackchan_stream_playing());
}

static mrb_value
stream_report(mrb_state *mrb, mrb_value self)
{
  return mrb_str_new_cstr(mrb, stackchan_stream_report());
}

static mrb_value
stream_level(mrb_state *mrb, mrb_value self)
{
  return mrb_int_value(mrb, stackchan_voice_port_level());
}

void stackchan_ear_define(mrb_state *mrb);

void
mrb_picoruby_stackchan_sound_gem_init(mrb_state *mrb)
{
  stackchan_ear_define(mrb);
  struct RClass *m = mrb_define_module(mrb, "StackchanStream");
  mrb_define_module_function(mrb, m, "open", stream_open, MRB_ARGS_NONE());
  mrb_define_module_function(mrb, m, "push", stream_push, MRB_ARGS_REQ(1));
  mrb_define_module_function(mrb, m, "finish", stream_finish, MRB_ARGS_NONE());
  mrb_define_module_function(mrb, m, "stop", stream_stop, MRB_ARGS_NONE());
  mrb_define_module_function(mrb, m, "playing?", stream_playing, MRB_ARGS_NONE());
  mrb_define_module_function(mrb, m, "report", stream_report, MRB_ARGS_NONE());
  mrb_define_module_function(mrb, m, "level", stream_level, MRB_ARGS_NONE());
}

void
mrb_picoruby_stackchan_sound_gem_final(mrb_state *mrb)
{
}
