#include <mruby.h>
#include <mruby/string.h>

static mrb_value
feeling_choose(mrb_state *mrb, mrb_value self)
{
  const char *text;
  mrb_int length;
  mrb_get_args(mrb, "s", &text, &length);
  const char *name = stackchan_feeling_choose(text, (size_t)length);
  return name ? mrb_str_new_cstr(mrb, name) : mrb_nil_value();
}

void
mrb_picoruby_stackchan_feeling_gem_init(mrb_state *mrb)
{
  struct RClass *m = mrb_define_module(mrb, "StackchanFeeling");
  mrb_define_module_function(mrb, m, "choose", feeling_choose, MRB_ARGS_REQ(1));
}

void
mrb_picoruby_stackchan_feeling_gem_final(mrb_state *mrb)
{
}
