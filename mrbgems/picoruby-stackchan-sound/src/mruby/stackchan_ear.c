#include <mruby.h>
#include <mruby/string.h>

#include "../../include/stackchan_line.h"

static mrb_value
line_open(mrb_state *mrb, mrb_value self)
{
  mrb_int mclk;
  mrb_get_args(mrb, "i", &mclk);
  return mrb_bool_value(stackchan_line_open((int)mclk));
}

static mrb_value
ear_start(mrb_state *mrb, mrb_value self)
{
  mrb_bool for_live = FALSE;
  mrb_get_args(mrb, "|b", &for_live);
  return mrb_bool_value(stackchan_ear_start(for_live));
}

static mrb_value
ear_stop(mrb_state *mrb, mrb_value self)
{
  stackchan_ear_stop();
  return mrb_nil_value();
}

static mrb_value
ear_read(mrb_state *mrb, mrb_value self)
{
  mrb_int room;
  mrb_get_args(mrb, "i", &room);
  if (room < 0) room = 0;
  mrb_value blocks = mrb_str_new(mrb, NULL, room);
  return mrb_str_resize(mrb, blocks, stackchan_ear_read((uint8_t *)RSTRING_PTR(blocks), room));
}

static mrb_value
ear_set(mrb_state *mrb, mrb_value self)
{
  const char *name;
  mrb_int value;
  mrb_get_args(mrb, "zi", &name, &value);
  return mrb_bool_value(stackchan_ear_set(name, (int)value));
}

static mrb_value
ear_record(mrb_state *mrb, mrb_value self)
{
  mrb_int samples;
  mrb_get_args(mrb, "i", &samples);
  return mrb_bool_value(stackchan_ear_record((int)samples));
}

static mrb_value
ear_tape(mrb_state *mrb, mrb_value self)
{
  mrb_int at, room;
  mrb_get_args(mrb, "ii", &at, &room);
  if (at < 0 || room < 0) return mrb_str_new(mrb, NULL, 0);
  mrb_value part = mrb_str_new(mrb, NULL, room);
  return mrb_str_resize(mrb, part, stackchan_ear_tape(at, (uint8_t *)RSTRING_PTR(part), room));
}

static mrb_value
ear_probe(mrb_state *mrb, mrb_value self)
{
  return mrb_bool_value(stackchan_ear_probe());
}

static mrb_value
ear_report(mrb_state *mrb, mrb_value self)
{
  return mrb_str_new_cstr(mrb, stackchan_ear_report());
}

void
stackchan_ear_define(mrb_state *mrb)
{
  struct RClass *m = mrb_define_module(mrb, "StackchanEar");
  mrb_define_module_function(mrb, m, "open", line_open, MRB_ARGS_REQ(1));
  mrb_define_module_function(mrb, m, "start", ear_start, MRB_ARGS_OPT(1));
  mrb_define_module_function(mrb, m, "stop", ear_stop, MRB_ARGS_NONE());
  mrb_define_module_function(mrb, m, "read", ear_read, MRB_ARGS_REQ(1));
  mrb_define_module_function(mrb, m, "set", ear_set, MRB_ARGS_REQ(2));
  mrb_define_module_function(mrb, m, "record", ear_record, MRB_ARGS_REQ(1));
  mrb_define_module_function(mrb, m, "tape", ear_tape, MRB_ARGS_REQ(2));
  mrb_define_module_function(mrb, m, "probe", ear_probe, MRB_ARGS_NONE());
  mrb_define_module_function(mrb, m, "report", ear_report, MRB_ARGS_NONE());
}
