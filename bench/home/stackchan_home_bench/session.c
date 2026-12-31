/* What a control session with Muse takes: its task, a TLS connection and the SDK's session buffers, beside the task that opened it. */
#include "bench.h"

#include <esp_tls.h>
#include <freertos/FreeRTOS.h>
#include <freertos/semphr.h>
#include <freertos/task.h>
#include <muse_stack.h>
#include <string.h>

/* NOISE_CTRL_STACK of the SDK's noise_control.cpp, and ws_control_task's and vm_auth_refresh_task's of its app.c. */
#define SESSION_STACK 12288
#define OPENER_STACK 8192

/* What run_session() of noise_control.cpp allocates with PSRAM, in its order: PSRAM first, as it does. */
static const size_t BUFFERS[] = { 32 + 64 * 1024, 64 * 1024, 12 * 1024, 12 * 1024, 64 * 1024, 64 * 1024 };
#define BUFFER_COUNT (sizeof(BUFFERS) / sizeof(BUFFERS[0]))

static const cJSON *asked;
static SemaphoreHandle_t answered;
static muse_task_slot_t slot;

static void
session_task(void *arg)
{
  const char *ca = cJSON_GetStringValue(cJSON_GetObjectItem(asked, "ca"));
  esp_tls_cfg_t cfg = {
    .cacert_buf = (const unsigned char *)ca,
    .cacert_bytes = strlen(ca) + 1,
    .common_name = "muse.test",
    .timeout_ms = 30000,
  };
  void *opener = heap_caps_malloc(OPENER_STACK, INTERNAL);
  esp_tls_t *tls = esp_tls_init();
  int connected = esp_tls_conn_new_sync("10.0.2.2", 8, cJSON_GetNumberValue(cJSON_GetObjectItem(asked, "port")), &cfg, tls);
  char reply[8] = "";
  if (connected == 1) {
    esp_tls_conn_write(tls, "ping\n", 5);
    esp_tls_conn_read(tls, reply, sizeof(reply) - 1);
  }
  heap_caps_free(opener);
  int got = 0;
  for (size_t i = 0; i < BUFFER_COUNT; i++) {
    void *buffer = heap_caps_malloc(BUFFERS[i], MALLOC_CAP_SPIRAM | MALLOC_CAP_8BIT);
    if (!buffer) buffer = malloc(BUFFERS[i]);
    if (buffer) got++;
  }
  say("{\"connected\":%s,\"buffers\":%d,\"of\":%d}\n", strcmp(reply, "pong\n") == 0 ? "true" : "false", got, (int)BUFFER_COUNT);
  xSemaphoreGive(answered);
  for (;;) vTaskDelay(portMAX_DELAY);
}

void
bench_session(const cJSON *request)
{
  if (answered) return;
  asked = request;
  answered = xSemaphoreCreateBinary();
  if (muse_task_slot_run(&slot, session_task, "noise_ctrl", SESSION_STACK, NULL, 5, NULL, tskNO_AFFINITY) != pdPASS) {
    say("{\"connected\":false,\"why\":\"no task\"}\n");
    return;
  }
  xSemaphoreTake(answered, portMAX_DELAY);
}
