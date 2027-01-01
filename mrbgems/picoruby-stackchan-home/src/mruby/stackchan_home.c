#include <mruby.h>
#include <mruby/string.h>

void stackchan_call_define(mrb_state *mrb);

static mrb_value
home_p(mrb_state *mrb, mrb_value self)
{
  return mrb_bool_value(stackchan_home_is_home());
}

static mrb_value
restart_as_home(mrb_state *mrb, mrb_value self)
{
  return mrb_bool_value(stackchan_home_restart_as(true));
}

static mrb_value
restart_as_phone(mrb_state *mrb, mrb_value self)
{
  return mrb_bool_value(stackchan_home_restart_as(false));
}

static mrb_value
online_p(mrb_state *mrb, mrb_value self)
{
  return mrb_bool_value(stackchan_home_online());
}

static mrb_value
setup_code(mrb_state *mrb, mrb_value self)
{
  char code[STACKCHAN_HOME_SETUP_CODE_SIZE];
  return stackchan_home_setup_code(code) ? mrb_str_new_cstr(mrb, code) : mrb_nil_value();
}

static mrb_value
press(mrb_state *mrb, mrb_value self)
{
  stackchan_home_press();
  return mrb_nil_value();
}

void
mrb_picoruby_stackchan_home_gem_init(mrb_state *mrb)
{
  struct RClass *m = mrb_define_module(mrb, "StackchanHome");
  mrb_define_module_function(mrb, m, "home?", home_p, MRB_ARGS_NONE());
  mrb_define_module_function(mrb, m, "restart_as_home", restart_as_home, MRB_ARGS_NONE());
  mrb_define_module_function(mrb, m, "restart_as_phone", restart_as_phone, MRB_ARGS_NONE());
  mrb_define_module_function(mrb, m, "online?", online_p, MRB_ARGS_NONE());
  mrb_define_module_function(mrb, m, "setup_code", setup_code, MRB_ARGS_NONE());
  mrb_define_module_function(mrb, m, "press", press, MRB_ARGS_NONE());
  stackchan_call_define(mrb);
}

void
mrb_picoruby_stackchan_home_gem_final(mrb_state *mrb)
{
}
