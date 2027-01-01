#include "bench.h"

#include <config_store.h>
#include <driver/uart.h>
#include <freertos/FreeRTOS.h>
#include <freertos/task.h>
#include <stackchan_home.h>
#include <stdarg.h>
#include <stdio.h>
#include <string.h>

#define PORT UART_NUM_1
#define LINE_BYTES 4096
#define STACK 6144
#define MAX_TASKS 40

static EXT_RAM_BSS_ATTR char line[LINE_BYTES];
static EXT_RAM_BSS_ATTR TaskStatus_t tasks[MAX_TASKS];

void
say(const char *format, ...)
{
  char text[600];
  va_list args;
  va_start(args, format);
  int size = vsnprintf(text, sizeof(text), format, args);
  va_end(args);
  uart_write_bytes(PORT, text, size < (int)sizeof(text) ? size : (int)sizeof(text) - 1);
}

static void
say_ram(void)
{
  say("{\"free\":%u,\"least\":%u,\"largest\":%u,\"dma\":%u,\"psram\":%u,\"stacks\":{",
      (unsigned)heap_caps_get_free_size(INTERNAL), (unsigned)heap_caps_get_minimum_free_size(INTERNAL),
      (unsigned)heap_caps_get_largest_free_block(INTERNAL), (unsigned)heap_caps_get_free_size(MALLOC_CAP_DMA),
      (unsigned)heap_caps_get_free_size(MALLOC_CAP_SPIRAM));
  UBaseType_t count = uxTaskGetSystemState(tasks, MAX_TASKS, NULL);
  for (UBaseType_t i = 0; i < count; i++) {
    say("%s\"%s\":%u", i ? "," : "", tasks[i].pcTaskName, (unsigned)tasks[i].usStackHighWaterMark);
  }
  say("}}\n");
}

static bool
set_up(void)
{
  return config_set_str("node_id", "gadget-bench") && config_set_str("ssid", "bench") && config_set_str("password", "not-a-real-one")
      && config_set_token_pair("bench", "bench", 0) && config_mark_setup_complete();
}

static void
on_line(void)
{
  if (strcmp(line, "?ram") == 0) say_ram();
  else if (strcmp(line, "?low") == 0) bench_say_low();
  else if (strcmp(line, "?call") == 0) bench_say_call();
  else if (strcmp(line, "call") == 0) bench_call(true);
  else if (strcmp(line, "hang up") == 0) bench_call(false);
  else if (strcmp(line, "tunnel") == 0) bench_tunnel();
  else if (strcmp(line, "?mode") == 0) say("{\"home\":%s}\n", stackchan_home_is_home() ? "true" : "false");
  else if (strcmp(line, "?code") == 0) {
    char code[STACKCHAN_HOME_SETUP_CODE_SIZE] = "";
    stackchan_home_setup_code(code);
    say("{\"code\":\"%s\"}\n", code);
  }
  else if (strcmp(line, "done") == 0) say("{\"done\":%s}\n", set_up() ? "true" : "false");
  else if (strcmp(line, "half") == 0) say("{\"done\":%s}\n", config_mark_setup_complete() ? "true" : "false");
  else if (strcmp(line, "home") == 0) stackchan_home_restart_as(true);
  else if (strcmp(line, "phone") == 0) stackchan_home_restart_as(false);
  else if (strcmp(line, "net") == 0) {
    int took;
    bool up = bench_network_up(&took);
    say("{\"net\":%s,\"took\":%d}\n", up ? "true" : "false", took);
  }
  else if (line[0] == '!') {
    cJSON *request = cJSON_Parse(line + 1);
    bench_session(request);
    cJSON_Delete(request);
  }
}

static void
bench_task(void *arg)
{
  size_t len = 0;
  ESP_ERROR_CHECK(uart_driver_install(PORT, 1024, 0, 0, NULL, 0));
  for (;;) {
    char byte;
    if (uart_read_bytes(PORT, &byte, 1, portMAX_DELAY) != 1) continue;
    if (byte == '\n') {
      line[len] = '\0';
      on_line();
      len = 0;
    }
    else if (len < LINE_BYTES - 1) line[len++] = byte;
  }
}

__attribute__((constructor)) static void
start(void)
{
  xTaskCreate(bench_task, "bench", STACK, NULL, 5, NULL);
}
