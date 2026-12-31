#include <mruby.h>
#include <mruby/string.h>

static mrb_value
live_start(mrb_state *mrb, mrb_value self)
{
  mrb_int quality;
  mrb_get_args(mrb, "i", &quality);
  return mrb_bool_value(stackchan_live_start((int)quality));
}

static mrb_value
live_stop(mrb_state *mrb, mrb_value self)
{
  stackchan_live_stop();
  return mrb_nil_value();
}

static mrb_value
live_number(mrb_state *mrb, mrb_value self)
{
  const int number = live_door_number();
  return number == LIVE_DOOR_NO_NUMBER ? mrb_nil_value() : mrb_int_value(mrb, number);
}

static mrb_value
live_wants_sound(mrb_state *mrb, mrb_value self)
{
  return mrb_bool_value(stackchan_live_wants(STACKCHAN_LIVE_SOUND));
}

static mrb_value
live_refuse_sound(mrb_state *mrb, mrb_value self)
{
  mrb_int reason;
  mrb_get_args(mrb, "i", &reason);
  stackchan_live_refuse_sound((int)reason);
  return mrb_nil_value();
}

static mrb_value
live_report(mrb_state *mrb, mrb_value self)
{
  return mrb_str_new_cstr(mrb, stackchan_live_report());
}

void
mrb_picoruby_stackchan_live_gem_init(mrb_state *mrb)
{
  struct RClass *m = mrb_define_module(mrb, "StackchanLive");
  mrb_define_const(mrb, m, "PSM", mrb_fixnum_value(STACKCHAN_LIVE_PSM));
  mrb_define_module_function(mrb, m, "start", live_start, MRB_ARGS_REQ(1));
  mrb_define_module_function(mrb, m, "stop", live_stop, MRB_ARGS_NONE());
  mrb_define_module_function(mrb, m, "number", live_number, MRB_ARGS_NONE());
  mrb_define_const(mrb, m, "IN_USE", mrb_fixnum_value(STACKCHAN_LIVE_IN_USE));
  mrb_define_const(mrb, m, "BROKEN", mrb_fixnum_value(STACKCHAN_LIVE_BROKEN));
  mrb_define_module_function(mrb, m, "wants_sound", live_wants_sound, MRB_ARGS_NONE());
  mrb_define_module_function(mrb, m, "refuse_sound", live_refuse_sound, MRB_ARGS_REQ(1));
  mrb_define_module_function(mrb, m, "report", live_report, MRB_ARGS_NONE());
}

void
mrb_picoruby_stackchan_live_gem_final(mrb_state *mrb)
{
}
