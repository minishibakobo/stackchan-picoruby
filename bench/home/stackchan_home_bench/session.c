#include "bench.h"

#include <esp_tls.h>
#include <freertos/FreeRTOS.h>
#include <freertos/idf_additions.h>
#include <freertos/semphr.h>
#include <freertos/task.h>
#include <muse_stack.h>
#include <string.h>

#define SESSION_STACK 12288
#define OPENER_STACK 8192

static const size_t BUFFERS[] = { 32 + 64 * 1024, 64 * 1024, 12 * 1024, 12 * 1024, 64 * 1024, 64 * 1024 };
#define BUFFER_COUNT (sizeof(BUFFERS) / sizeof(BUFFERS[0]))

static const cJSON *asked;
static SemaphoreHandle_t answered;
static muse_task_slot_t slot;
static bool control_is_up, voice_is_up;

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

static bool
run_session(bool voice)
{
  if (voice) return xTaskCreateWithCaps(session_task, "voice_tls", SESSION_STACK, NULL, 5, NULL, MALLOC_CAP_SPIRAM | MALLOC_CAP_8BIT) == pdPASS;
  return muse_task_slot_run(&slot, session_task, "noise_ctrl", SESSION_STACK, NULL, 5, NULL, tskNO_AFFINITY) == pdPASS;
}

void
bench_session(const cJSON *request)
{
  const bool voice = cJSON_IsTrue(cJSON_GetObjectItem(request, "voice"));
  bool *up = voice ? &voice_is_up : &control_is_up;
  if (*up) return;
  *up = true;
  asked = request;
  if (!answered) answered = xSemaphoreCreateBinary();
  if (!run_session(voice)) {
    say("{\"connected\":false,\"why\":\"no task\"}\n");
    return;
  }
  xSemaphoreTake(answered, portMAX_DELAY);
}
