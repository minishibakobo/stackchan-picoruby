#include <driver/gpio.h>
#include <esp_heap_caps.h>
#include <esp_log.h>
#include <esp_task.h>
#include <freertos/FreeRTOS.h>
#include <freertos/task.h>
#include <picoruby.h>
#include "hal.h"

extern const uint8_t muse_ruby_app[];
extern mrb_state *global_mrb;

static const char *TAG = "muse_ruby";
void *muse_ruby_heap;

static void
run(void)
{
  const size_t size = CONFIG_MUSE_RUBY_HEAP_KB * 1024;
#if CONFIG_SPIRAM
  muse_ruby_heap = heap_caps_malloc(size, MALLOC_CAP_SPIRAM | MALLOC_CAP_8BIT);
#endif
  if (!muse_ruby_heap) muse_ruby_heap = heap_caps_malloc(size, MALLOC_CAP_INTERNAL | MALLOC_CAP_8BIT);
  mrb_state *mrb = muse_ruby_heap ? mrb_open_with_custom_alloc(muse_ruby_heap, size) : NULL;
  if (!mrb) {
    ESP_LOGE(TAG, "no VM in %d KB: the gadget goes on without Ruby", CONFIG_MUSE_RUBY_HEAP_KB);
    heap_caps_free(muse_ruby_heap);
    return;
  }
  if (mrb->exc) {
    mrb_print_error(mrb);
    mrb->exc = NULL;
  }
  global_mrb = mrb;
  mrc_irep *irep = mrb_read_irep(mrb, muse_ruby_app);
  mrc_ccontext *cc = mrc_ccontext_new(mrb);
  mrb_value task = mrc_create_task(cc, irep, mrb_str_new_lit(mrb, "muse"), mrb_nil_value(), mrb_obj_value(mrb->top_self));
  if (!mrb_nil_p(task)) mrb_task_run(mrb);
  if (mrb->exc) mrb_print_error(mrb);
  ESP_LOGE(TAG, "the Ruby program ended: its commands time out from now on");
}

static void
muse_ruby_task(void *arg)
{
#if CONFIG_MUSE_RUBY_POWER_GPIO >= 0
  gpio_set_direction(CONFIG_MUSE_RUBY_POWER_GPIO, GPIO_MODE_OUTPUT);
  gpio_set_level(CONFIG_MUSE_RUBY_POWER_GPIO, 1);
#endif
  run();
  vTaskDelete(NULL);
}

// app_main() is the SDK's. ESP-IDF calls constructors with the heap up and the scheduler not yet started,
// so the VM takes its heap while it is whole, and is up long before the first session registers commands.
__attribute__((constructor)) void
muse_ruby_start(void)
{
  xTaskCreatePinnedToCore(muse_ruby_task, "muse_ruby", CONFIG_MUSE_RUBY_STACK, NULL,
                          ESP_TASK_MAIN_PRIO, NULL, ESP_TASK_MAIN_CORE);
}
