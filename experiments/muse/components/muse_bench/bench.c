// UART1 stands for the control session: a line in is a control message (or a ?question), a line out is what the gadget sends.
#include "bench.h"
#include <driver/uart.h>
#include <esp_heap_caps.h>
#include <freertos/FreeRTOS.h>
#include <freertos/task.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define PORT UART_NUM_1
#define LINE_MAX_BYTES 4096
#define SESSION_STACK 12288
#define SESSION_PRIORITY 5
#define INTERNAL (MALLOC_CAP_INTERNAL | MALLOC_CAP_8BIT)

bool muse_bench_ready(void);
char *muse_bench_register(void);
void muse_bench_inbound(const uint8_t *prefixed, size_t len, uint64_t generation);
char *muse_bench_outbound(uint64_t generation);

#ifdef MUSE_BENCH_RUBY
// PicoRuby's hal.h and estalloc.h.
typedef struct {
  unsigned int total, used, free, max_free, frag;
} vm_heap_t;
void picorb_heap_stat(vm_heap_t *stat);
#endif

static uint64_t generation = 1;

void
say(const char *format, ...)
{
  char line[160];
  va_list args;
  va_start(args, format);
  int size = vsnprintf(line, sizeof(line), format, args);
  va_end(args);
  uart_write_bytes(PORT, line, size);
}

static void
say_json(char *json)
{
  uart_write_bytes(PORT, json ? json : "null", json ? strlen(json) : 4);
  uart_write_bytes(PORT, "\n", 1);
  cJSON_free(json);
}

static void
say_ram(void)
{
  say("{\"ram\":{\"free\":%u,\"least\":%u,\"largest\":%u,\"psram_free\":%u},\"stacks\":{",
      (unsigned)heap_caps_get_free_size(INTERNAL), (unsigned)heap_caps_get_minimum_free_size(INTERNAL),
      (unsigned)heap_caps_get_largest_free_block(INTERNAL), (unsigned)heap_caps_get_free_size(MALLOC_CAP_SPIRAM));
  static TaskStatus_t tasks[32];
  UBaseType_t count = uxTaskGetSystemState(tasks, 32, NULL);
  for (UBaseType_t i = 0; i < count; i++) {
    say("%s\"%s\":%u", i ? "," : "", tasks[i].pcTaskName, (unsigned)tasks[i].usStackHighWaterMark);
  }
#ifdef MUSE_BENCH_RUBY
  vm_heap_t vm = {0};
  picorb_heap_stat(&vm);
  say("},\"vm\":{\"total\":%u,\"used\":%u,\"largest\":%u", vm.total, vm.used, vm.max_free);
#endif
  say("}}\n");
}

static void
on_line(uint8_t *prefixed, size_t len)
{
  const char *line = (const char *)prefixed + 4;
  if (strcmp(line, "?ram") == 0) say_ram();
  else if (strcmp(line, "?ready") == 0) say("{\"ready\":%s}\n", muse_bench_ready() ? "true" : "false");
  else if (strcmp(line, "?register") == 0) say_json(muse_bench_register());
  else if (strcmp(line, "?new_session") == 0) say("{\"session\":%u}\n", (unsigned)++generation);
  else if (line[0] == '!') {
    cJSON *request = cJSON_Parse(line + 1);
    muse_bench_session(request);
    cJSON_Delete(request);
  }
  else {
    for (int i = 0; i < 4; i++) prefixed[i] = len >> (8 * i);
    muse_bench_inbound(prefixed, len + 4, generation);
  }
}

static void
bench_task(void *arg)
{
  static uint8_t line[4 + LINE_MAX_BYTES];
  size_t len = 0;
  ESP_ERROR_CHECK(uart_driver_install(PORT, 4096, 0, 0, NULL, 0));
  for (;;) {
    uint8_t byte;
    int got = uart_read_bytes(PORT, &byte, 1, len ? pdMS_TO_TICKS(100) : 1);
    if (got == 1 && byte == '\n') {
      line[4 + len] = '\0';
      on_line(line, len);
      len = 0;
    }
    else if (got == 1 && len < LINE_MAX_BYTES - 1) {
      line[4 + len++] = byte;
    }
    if (len == 0 && muse_bench_ready()) {
      char *json = muse_bench_outbound(generation);
      if (json) say_json(json);
    }
  }
}

__attribute__((constructor)) void
muse_bench_start(void)
{
  xTaskCreate(bench_task, "bench", SESSION_STACK, NULL, SESSION_PRIORITY, NULL);
}
