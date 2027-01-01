#include <mruby.h>

static mrb_value
ready_p(mrb_state *mrb, mrb_value self)
{
  return mrb_bool_value(stackchan_call_port_ready());
}

static mrb_value
start(mrb_state *mrb, mrb_value self)
{
  return mrb_bool_value(stackchan_call_start());
}

static mrb_value
hang_up(mrb_state *mrb, mrb_value self)
{
  stackchan_call_hang_up();
  return mrb_nil_value();
}

static mrb_value
on_p(mrb_state *mrb, mrb_value self)
{
  return mrb_bool_value(stackchan_call_is_on());
}

void
stackchan_call_define(mrb_state *mrb)
{
  struct RClass *m = mrb_define_module(mrb, "StackchanCall");
  mrb_define_module_function(mrb, m, "ready?", ready_p, MRB_ARGS_NONE());
  mrb_define_module_function(mrb, m, "start", start, MRB_ARGS_NONE());
  mrb_define_module_function(mrb, m, "hang_up", hang_up, MRB_ARGS_NONE());
  mrb_define_module_function(mrb, m, "on?", on_p, MRB_ARGS_NONE());
}
