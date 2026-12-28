#include <mruby.h>
#include <mruby/string.h>

static mrb_value
camera_start(mrb_state *mrb, mrb_value self)
{
  mrb_int interval_ms = STACKCHAN_CAMERA_INTERVAL_MS;
  mrb_get_args(mrb, "|i", &interval_ms);
  return mrb_bool_value(stackchan_camera_start((int)interval_ms));
}

static mrb_value
camera_state(mrb_state *mrb, mrb_value self)
{
  return mrb_symbol_value(mrb_intern_cstr(mrb, stackchan_camera_state_name()));
}

static mrb_value
camera_stop(mrb_state *mrb, mrb_value self)
{
  stackchan_camera_stop();
  return mrb_nil_value();
}

static mrb_value
camera_thumbnail(mrb_state *mrb, mrb_value self)
{
  const uint8_t *picture = stackchan_camera_thumbnail();
  return picture ? mrb_str_new(mrb, (const char *)picture, STACKCHAN_CAMERA_THUMB_BYTES) : mrb_nil_value();
}

static mrb_value
camera_shoot(mrb_state *mrb, mrb_value self)
{
  mrb_int quality;
  mrb_get_args(mrb, "i", &quality);
  return mrb_bool_value(stackchan_camera_shoot((int)quality));
}

static mrb_value
camera_jpeg_size(mrb_state *mrb, mrb_value self)
{
  return mrb_int_value(mrb, (mrb_int)stackchan_camera_jpeg_size());
}

static mrb_value
camera_jpeg_part(mrb_state *mrb, mrb_value self)
{
  mrb_int at, size;
  mrb_get_args(mrb, "ii", &at, &size);
  const uint8_t *part = NULL;
  const size_t got = at < 0 || size < 0 ? 0 : stackchan_camera_jpeg_part((size_t)at, (size_t)size, &part);
  return mrb_str_new(mrb, (const char *)part, got);
}

static mrb_value
camera_report(mrb_state *mrb, mrb_value self)
{
  return mrb_str_new_cstr(mrb, stackchan_camera_report());
}

void
mrb_picoruby_stackchan_camera_gem_init(mrb_state *mrb)
{
  struct RClass *m = mrb_define_module(mrb, "StackchanCamera");
  mrb_define_module_function(mrb, m, "start", camera_start, MRB_ARGS_OPT(1));
  mrb_define_module_function(mrb, m, "state", camera_state, MRB_ARGS_NONE());
  mrb_define_module_function(mrb, m, "stop", camera_stop, MRB_ARGS_NONE());
  mrb_define_module_function(mrb, m, "thumbnail", camera_thumbnail, MRB_ARGS_NONE());
  mrb_define_module_function(mrb, m, "shoot", camera_shoot, MRB_ARGS_REQ(1));
  mrb_define_module_function(mrb, m, "jpeg_size", camera_jpeg_size, MRB_ARGS_NONE());
  mrb_define_module_function(mrb, m, "jpeg_part", camera_jpeg_part, MRB_ARGS_REQ(2));
  mrb_define_module_function(mrb, m, "report", camera_report, MRB_ARGS_NONE());
}

void
mrb_picoruby_stackchan_camera_gem_final(mrb_state *mrb)
{
}
