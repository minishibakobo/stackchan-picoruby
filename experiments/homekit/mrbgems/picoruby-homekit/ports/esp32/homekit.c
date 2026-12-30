#include "../../include/homekit.h"

#include <string.h>
#include <freertos/FreeRTOS.h>
#include <freertos/queue.h>
#include <freertos/semphr.h>
#include <freertos/task.h>
#include <hap.h>
#include <hap_apple_chars.h>
#include <hap_apple_servs.h>

#define WRITE_QUEUE_LENGTH 16
#define MAX_SWITCHES 8
#define START_TASK_STACK 4096

#ifndef HOMEKIT_TRANSPORT
#define HOMEKIT_TRANSPORT HAP_TRANSPORT_WIFI
#endif

static QueueHandle_t writes;
static hap_acc_t *accessory;
static int switch_count;

static int
identify(hap_acc_t *acc)
{
  return HAP_SUCCESS;
}

static int
on_switch_write(hap_write_data_t write_data[], int count, void *serv_priv, void *write_priv)
{
  int ret = HAP_SUCCESS;
  for (int i = 0; i < count; i++) {
    hap_write_data_t *write = &write_data[i];
    if (strcmp(hap_char_get_type_uuid(write->hc), HAP_CHAR_UUID_ON) != 0) {
      *(write->status) = HAP_STATUS_RES_ABSENT;
      ret = HAP_FAIL;
      continue;
    }
    homekit_write_t queued = { .switch_id = (int)(intptr_t)serv_priv, .on = write->val.b };
    if (xQueueSend(writes, &queued, 0) != pdTRUE) {
      *(write->status) = HAP_STATUS_RES_BUSY;
      ret = HAP_FAIL;
      continue;
    }
    hap_char_update_val(write->hc, &write->val);
    *(write->status) = HAP_STATUS_SUCCESS;
  }
  return ret;
}

bool
HOMEKIT_setup(const char *name, const char *setup_code, const char *setup_id)
{
  if (accessory) return false;
  if (!writes) writes = xQueueCreate(WRITE_QUEUE_LENGTH, sizeof(homekit_write_t));
  if (!writes || hap_init(HOMEKIT_TRANSPORT) != HAP_SUCCESS) return false;

  hap_acc_cfg_t cfg = {
    .name = (char *)name,
    .manufacturer = "PicoRuby",
    .model = "picoruby-homekit",
    .serial_num = "0001",
    .fw_rev = "0.0.1",
    .hw_rev = "1.0",
    .pv = "1.1.0",
    .identify_routine = identify,
    .cid = HAP_CID_SWITCH,
  };
  accessory = hap_acc_create(&cfg);
  if (!accessory) return false;

  uint8_t product_data[] = { 'E', 'S', 'P', '3', '2', 'H', 'A', 'P' };
  hap_acc_add_product_data(accessory, product_data, sizeof(product_data));
  hap_set_setup_code(setup_code);
  return hap_set_setup_id(setup_id) == HAP_SUCCESS;
}

int
HOMEKIT_add_switch(const char *name)
{
  if (!accessory || switch_count == MAX_SWITCHES) return -1;
  hap_serv_t *service = hap_serv_switch_create(false);
  if (!service) return -1;
  if (hap_serv_add_char(service, hap_char_name_create((char *)name)) != HAP_SUCCESS) {
    hap_serv_delete(service);
    return -1;
  }
  hap_serv_set_priv(service, (void *)(intptr_t)switch_count);
  hap_serv_set_write_cb(service, on_switch_write);
  hap_acc_add_serv(accessory, service);
  return switch_count++;
}

typedef struct {
  SemaphoreHandle_t done;
  int result;
} start_request_t;

static void
start_task(void *arg)
{
  start_request_t *request = arg;
  hap_add_accessory(accessory);
  request->result = hap_start();
  xSemaphoreGive(request->done);
  vTaskDelete(NULL);
}

bool
HOMEKIT_start(void)
{
  if (!accessory) return false;
  start_request_t request = { .done = xSemaphoreCreateBinary(), .result = HAP_FAIL };
  if (!request.done) return false;
  if (xTaskCreate(start_task, "homekit_start", START_TASK_STACK, &request, uxTaskPriorityGet(NULL), NULL) == pdPASS) {
    xSemaphoreTake(request.done, portMAX_DELAY);
  }
  vSemaphoreDelete(request.done);
  hap_set_debug_level(HAP_DEBUG_LEVEL_WARN);
  return request.result == HAP_SUCCESS;
}

bool
HOMEKIT_take_write(homekit_write_t *write)
{
  return writes && xQueueReceive(writes, write, 0) == pdTRUE;
}
