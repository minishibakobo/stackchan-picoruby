#include <mruby.h>

static mrb_value
stack_free(mrb_state *mrb, mrb_value self)
{
  return mrb_int_value(mrb, stackchan_board_stack_free());
}

static mrb_value
drop_central(mrb_state *mrb, mrb_value self)
{
  return mrb_bool_value(stackchan_board_drop_central());
}

void
mrb_picoruby_stackchan_board_gem_init(mrb_state *mrb)
{
  struct RClass *m = mrb_define_module(mrb, "StackchanBoard");
  mrb_define_module_function(mrb, m, "stack_free", stack_free, MRB_ARGS_NONE());
  mrb_define_module_function(mrb, m, "drop_central", drop_central, MRB_ARGS_NONE());
}

void
mrb_picoruby_stackchan_board_gem_final(mrb_state *mrb)
{
}
