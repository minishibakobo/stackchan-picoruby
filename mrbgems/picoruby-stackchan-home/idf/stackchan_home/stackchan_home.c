#include "stackchan_home.h"

#include <button.h>
#include <config_store.h>
#include <esp_bt.h>
#include <esp_heap_caps.h>
#include <esp_log.h>
#include <esp_netif.h>
#include <esp_random.h>
#include <esp_system.h>
#include <freertos/FreeRTOS.h>
#include <freertos/task.h>
#include <nvs.h>
#include <nvs_flash.h>
#include <picoruby-esp32.h>
#include <stdio.h>
#include <string.h>

#define NAMESPACE "stackchan"
#define MODE_KEY "home"
#define SETUP_CODE_KEY "hap_code"
#define PRESS_MS 300

void muse_app_main(void);

static const char *TAG = "stackchan_home";
static bool home;
static volatile TickType_t pressed_at;
static volatile bool was_pressed;

static bool
read_mode(void)
{
  nvs_handle_t nvs;
  uint8_t value = 0;
  if (nvs_open(NAMESPACE, NVS_READONLY, &nvs) != ESP_OK) return false;
  nvs_get_u8(nvs, MODE_KEY, &value);
  nvs_close(nvs);
  return value == 1;
}

bool
stackchan_home_is_home(void)
{
  return home;
}

bool
stackchan_home_restart_as(bool as_home)
{
  nvs_handle_t nvs;
  if (nvs_open(NAMESPACE, NVS_READWRITE, &nvs) != ESP_OK) return false;
  esp_err_t err = nvs_set_u8(nvs, MODE_KEY, as_home);
  if (err == ESP_OK) err = nvs_commit(nvs);
  nvs_close(nvs);
  if (err != ESP_OK) return false;
  esp_restart();
}

bool
stackchan_home_online(void)
{
  if (!config_setup_complete()) return false;
  esp_netif_ip_info_t ip;
  esp_netif_t *netif = esp_netif_get_default_netif();
  return netif && esp_netif_get_ip_info(netif, &ip) == ESP_OK && ip.ip.addr != 0;
}

static void
make_setup_code(char code[STACKCHAN_HOME_SETUP_CODE_SIZE])
{
  unsigned digits;
  do {
    digits = esp_random() % 100000000;
  } while (digits % 11111111 == 0 || digits == 12345678 || digits == 87654321);
  snprintf(code, STACKCHAN_HOME_SETUP_CODE_SIZE, "%03u-%02u-%03u", digits / 100000 % 1000, digits / 1000 % 100, digits % 1000);
}

bool
stackchan_home_setup_code(char code[STACKCHAN_HOME_SETUP_CODE_SIZE])
{
  nvs_handle_t nvs;
  size_t size = STACKCHAN_HOME_SETUP_CODE_SIZE;
  if (nvs_open(NAMESPACE, NVS_READWRITE, &nvs) != ESP_OK) return false;
  esp_err_t err = nvs_get_str(nvs, SETUP_CODE_KEY, code, &size);
  if (err == ESP_ERR_NVS_NOT_FOUND) {
    make_setup_code(code);
    err = nvs_set_str(nvs, SETUP_CODE_KEY, code);
    if (err == ESP_OK) err = nvs_commit(nvs);
  }
  nvs_close(nvs);
  return err == ESP_OK;
}

void
stackchan_home_press(void)
{
  pressed_at = xTaskGetTickCount();
  was_pressed = true;
}

static bool
read_press(bool *pressed)
{
  *pressed = was_pressed && xTaskGetTickCount() - pressed_at < pdMS_TO_TICKS(PRESS_MS);
  return true;
}

void
app_main(void)
{
  esp_err_t err = nvs_flash_init();
  home = err == ESP_OK && read_mode();
  ESP_LOGI(TAG, "mode: %s", home ? "home" : "iPhone");
  if (home) heap_caps_malloc_extmem_enable(CONFIG_STACKCHAN_HOME_MALLOC_INTERNAL);
#if CONFIG_STACKCHAN_HOME_RELEASE_BT
  if (home && config_setup_complete()) ESP_ERROR_CHECK_WITHOUT_ABORT(esp_bt_mem_release(ESP_BT_MODE_BLE));
#endif
  picoruby_esp32();
  if (!home) return;
  button_set_reader(read_press);
  muse_app_main();
}
