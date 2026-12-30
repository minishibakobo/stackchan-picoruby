// What QEMU's ESP32-S3 has no hardware for: it would wait for ever, or crash, in these.
#include <esp_err.h>
#include <stdbool.h>

esp_err_t
__wrap_led_strip_refresh(void *strip)
{
  return ESP_OK;
}

esp_err_t
__wrap_led_strip_clear(void *strip)
{
  return ESP_OK;
}

// It would calibrate the RF front end. esp_wifi_init() before it is the real one, with its RAM.
esp_err_t
__wrap_esp_wifi_start(void)
{
  return ESP_OK;
}

// The Bluetooth controller's exchange memory is not there. The SDK goes on without Bluetooth after this error.
// The real function stays linked, so that Bluetooth's static RAM is counted.
extern esp_err_t __real_nimble_port_init(void);
volatile bool muse_bench_bluetooth = false;

esp_err_t
__wrap_nimble_port_init(void)
{
  return muse_bench_bluetooth ? __real_nimble_port_init() : ESP_ERR_NOT_SUPPORTED;
}
