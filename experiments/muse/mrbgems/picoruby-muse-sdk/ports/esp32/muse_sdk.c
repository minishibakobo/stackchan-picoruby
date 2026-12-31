#include "../../include/muse_sdk.h"

#include <stdlib.h>
#include <string.h>
#include <esp_log.h>
#include <esp_timer.h>
#include <freertos/FreeRTOS.h>
#include <freertos/queue.h>
#include <freertos/semphr.h>
#include <noise_control.h>

// link.register holds every command in 8 KB, the SDK's own included.
#define MAX_COMMAND_TEXT 1536
// Muse waits this much longer than the gadget, so that it gets the gadget's own timeout.
#define MUSE_WAITS_LONGER_MS 2000

static const char *TAG = "muse_ruby";

typedef struct {
  char *name;
  char *description;
  cJSON *required;
  cJSON *optional;
  uint32_t timeout_ms;
} command_t;

typedef struct {
  bool used;
  bool answered;
  int command;
  cJSON *params;
  char *request_id;
  uint64_t generation;
  int64_t deadline;
} slot_t;

static command_t commands[MUSE_MAX_COMMANDS];
static int command_count;
static size_t command_text;
static bool ready;

static slot_t slots[MUSE_MAX_REQUESTS];
static QueueHandle_t requests;
static SemaphoreHandle_t lock;
static esp_timer_handle_t timer;

static void on_deadline(void *arg);

__attribute__((constructor)) static void
init(void)
{
  static StaticQueue_t queue;
  static uint8_t queue_items[MUSE_MAX_REQUESTS];
  static StaticSemaphore_t mutex;
  requests = xQueueCreateStatic(MUSE_MAX_REQUESTS, sizeof(uint8_t), queue_items, &queue);
  lock = xSemaphoreCreateMutexStatic(&mutex);
}

static void
take_lock(void)
{
  xSemaphoreTake(lock, portMAX_DELAY);
}

static void
give_lock(void)
{
  xSemaphoreGive(lock);
}

static cJSON *
error_result(const char *code, const char *message)
{
  cJSON *result = cJSON_CreateObject();
  cJSON_AddBoolToObject(result, "ok", false);
  cJSON *error = cJSON_AddObjectToObject(result, "error");
  cJSON_AddStringToObject(error, "code", code);
  cJSON_AddStringToObject(error, "message", message);
  return result;
}

// With the lock held.
static void
arm_timer(void)
{
  int64_t next = INT64_MAX;
  for (int i = 0; i < MUSE_MAX_REQUESTS; i++) {
    if (slots[i].used && !slots[i].answered && slots[i].deadline < next) next = slots[i].deadline;
  }
  if (!timer) {
    const esp_timer_create_args_t args = { .callback = on_deadline, .name = "muse_deadline" };
    ESP_ERROR_CHECK(esp_timer_create(&args, &timer));
  }
  esp_timer_stop(timer);
  if (next != INT64_MAX) {
    int64_t wait = next - esp_timer_get_time();
    ESP_ERROR_CHECK(esp_timer_start_once(timer, wait > 0 ? wait : 1));
  }
}

// With the lock held. The first caller for a slot gets its request id and answers it; a later one gets NULL.
static char *
claim(slot_t *slot, uint64_t *generation)
{
  if (!slot->used || slot->answered) return NULL;
  slot->answered = true;
  char *request_id = slot->request_id;
  slot->request_id = NULL;
  *generation = slot->generation;
  return request_id;
}

static void
send(uint64_t generation, char *request_id, cJSON *result)
{
  noise_ctrl_send_command_result(generation, request_id, result);
  free(request_id);
}

static void
on_deadline(void *arg)
{
  for (int i = 0; i < MUSE_MAX_REQUESTS; i++) {
    uint64_t generation;
    char *request_id = NULL;
    take_lock();
    if (slots[i].used && slots[i].deadline <= esp_timer_get_time()) request_id = claim(&slots[i], &generation);
    give_lock();
    if (request_id) {
      ESP_LOGW(TAG, "a block did not answer in time");
      send(generation, request_id, error_result("timeout", "the Ruby block did not answer in time"));
    }
  }
  take_lock();
  arm_timer();
  give_lock();
}

// With the lock held.
static void
release(slot_t *slot)
{
  cJSON_Delete(slot->params);
  free(slot->request_id);
  *slot = (slot_t){0};
}

int
MUSE_add_command(const char *name, const char *description, cJSON *required, cJSON *optional, uint32_t timeout_ms)
{
  char *required_text = cJSON_PrintUnformatted(required);
  char *optional_text = cJSON_PrintUnformatted(optional);
  size_t text = strlen(name) + strlen(description);
  text += required_text ? strlen(required_text) : MAX_COMMAND_TEXT;
  text += optional_text ? strlen(optional_text) : MAX_COMMAND_TEXT;
  cJSON_free(required_text);
  cJSON_free(optional_text);

  int id = -1;
  take_lock();
  bool taken = false;
  for (int i = 0; i < command_count; i++) taken |= strcmp(commands[i].name, name) == 0;
  if (!taken && command_count < MUSE_MAX_COMMANDS && command_text + text <= MAX_COMMAND_TEXT) {
    command_t command = { strdup(name), strdup(description), required, optional, timeout_ms };
    if (command.name && command.description) {
      command_text += text;
      id = command_count++;
      commands[id] = command;
    }
    else {
      free(command.name);
      free(command.description);
    }
  }
  give_lock();
  if (id < 0) {
    cJSON_Delete(required);
    cJSON_Delete(optional);
  }
  return id;
}

void
MUSE_ready(void)
{
  take_lock();
  ready = true;
  give_lock();
  for (int i = 0; i < command_count; i++) ESP_LOGI(TAG, "command %s", commands[i].name);
  ESP_LOGI(TAG, "Muse.run with %d commands", command_count);
}

bool
MUSE_take(muse_request_t *request)
{
  uint8_t index;
  while (xQueueReceive(requests, &index, 0) == pdTRUE) {
    take_lock();
    slot_t *slot = &slots[index];
    bool late = slot->answered;
    if (late) release(slot);
    give_lock();
    if (late) continue;
    *request = (muse_request_t){ .slot = index, .command = slot->command, .params = slot->params };
    return true;
  }
  return false;
}

static bool
answer(int index, cJSON *result)
{
  if (index < 0 || index >= MUSE_MAX_REQUESTS) {
    cJSON_Delete(result);
    return false;
  }
  uint64_t generation;
  take_lock();
  char *request_id = claim(&slots[index], &generation);
  release(&slots[index]);
  arm_timer();
  give_lock();
  if (!request_id) {
    ESP_LOGW(TAG, "dropped a late answer");
    cJSON_Delete(result);
    return false;
  }
  send(generation, request_id, result);
  return true;
}

bool
MUSE_reply(int slot, cJSON *payload)
{
  cJSON *result = cJSON_CreateObject();
  cJSON_AddBoolToObject(result, "ok", true);
  if (!cJSON_AddItemToObject(result, "payload", payload)) {
    cJSON_Delete(payload);
    cJSON_Delete(result);
    return answer(slot, error_result("out_of_memory", "no memory for the block's result"));
  }
  return answer(slot, result);
}

bool
MUSE_fail(int slot, const char *code, const char *message)
{
  return answer(slot, error_result(code, message));
}

bool
MUSE_each_command(muse_command_visitor_t visit, void *context)
{
  take_lock();
  for (int i = 0; i < command_count; i++) {
    command_t *command = &commands[i];
    visit(context, command->name, command->description, cJSON_Duplicate(command->required, true),
          cJSON_Duplicate(command->optional, true), command->timeout_ms + MUSE_WAITS_LONGER_MS);
  }
  bool complete = ready;
  give_lock();
  return complete;
}

bool
MUSE_invoke(const char *command, const cJSON *params, uint64_t generation, const char *request_id)
{
  take_lock();
  int id = -1;
  for (int i = 0; i < command_count; i++) {
    if (strcmp(commands[i].name, command) == 0) id = i;
  }
  if (id < 0) {
    give_lock();
    return false;
  }
  bool queued = false;
  for (uint8_t i = 0; i < MUSE_MAX_REQUESTS && !queued; i++) {
    slot_t *slot = &slots[i];
    if (slot->used) continue;
    *slot = (slot_t){
      .used = true,
      .command = id,
      .params = params ? cJSON_Duplicate(params, true) : NULL,
      .request_id = strdup(request_id),
      .generation = generation,
      .deadline = esp_timer_get_time() + (int64_t)commands[id].timeout_ms * 1000,
    };
    if (!slot->request_id || (params && !slot->params) || xQueueSend(requests, &i, 0) != pdTRUE) {
      release(slot);
      break;
    }
    queued = true;
  }
  if (queued) arm_timer();
  give_lock();
  if (!queued) {
    noise_ctrl_send_command_result(generation, request_id, error_result("busy", "too many Ruby commands are waiting"));
  }
  return true;
}
