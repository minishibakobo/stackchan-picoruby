#include <mruby.h>
#include <mruby/string.h>

static mrb_value
aec_rehearse(mrb_state *mrb, mrb_value self)
{
  return mrb_str_new_cstr(mrb, stackchan_aec_rehearse());
}

void
mrb_picoruby_stackchan_aec_gem_init(mrb_state *mrb)
{
  struct RClass *m = mrb_define_module(mrb, "StackchanAec");
  mrb_define_module_function(mrb, m, "rehearse", aec_rehearse, MRB_ARGS_NONE());
}

void
mrb_picoruby_stackchan_aec_gem_final(mrb_state *mrb)
{
}
