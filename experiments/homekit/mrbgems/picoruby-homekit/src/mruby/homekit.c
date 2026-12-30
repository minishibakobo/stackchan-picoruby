#include <mruby.h>
#include <mruby/array.h>
#include <mruby/presym.h>

static mrb_value
mrb_s__setup(mrb_state *mrb, mrb_value self)
{
  const char *name, *setup_code, *setup_id;
  mrb_get_args(mrb, "zzz", &name, &setup_code, &setup_id);
  return mrb_bool_value(HOMEKIT_setup(name, setup_code, setup_id));
}

static mrb_value
mrb_s__add_switch(mrb_state *mrb, mrb_value self)
{
  const char *name;
  mrb_get_args(mrb, "z", &name);
  int id = HOMEKIT_add_switch(name);
  return id < 0 ? mrb_nil_value() : mrb_int_value(mrb, id);
}

static mrb_value
mrb_s__start(mrb_state *mrb, mrb_value self)
{
  return mrb_bool_value(HOMEKIT_start());
}

static mrb_value
mrb_s__take_write(mrb_state *mrb, mrb_value self)
{
  homekit_write_t write;
  if (!HOMEKIT_take_write(&write)) {
    return mrb_nil_value();
  }
  mrb_value pair = mrb_ary_new_capa(mrb, 2);
  mrb_ary_push(mrb, pair, mrb_int_value(mrb, write.switch_id));
  mrb_ary_push(mrb, pair, mrb_bool_value(write.on));
  return pair;
}

void
mrb_picoruby_homekit_gem_init(mrb_state *mrb)
{
  struct RClass *module_HomeKit = mrb_define_module_id(mrb, MRB_SYM(HomeKit));
  mrb_define_module_function_id(mrb, module_HomeKit, MRB_SYM(_setup), mrb_s__setup, MRB_ARGS_REQ(3));
  mrb_define_module_function_id(mrb, module_HomeKit, MRB_SYM(_add_switch), mrb_s__add_switch, MRB_ARGS_REQ(1));
  mrb_define_module_function_id(mrb, module_HomeKit, MRB_SYM(_start), mrb_s__start, MRB_ARGS_NONE());
  mrb_define_module_function_id(mrb, module_HomeKit, MRB_SYM(_take_write), mrb_s__take_write, MRB_ARGS_NONE());
}

void
mrb_picoruby_homekit_gem_final(mrb_state *mrb)
{
}
