/* QEMU has no radio: the start of Wi-Fi would never return, and the Bluetooth controller would crash.
   esp_wifi_init(), which takes most of Wi-Fi's RAM, is the real one. */
#include <esp_err.h>
#include <stdbool.h>

esp_err_t
__wrap_esp_wifi_start(void)
{
  return ESP_OK;
}

/* The real one stays linked, so that the static RAM of Bluetooth is counted. */
esp_err_t __real_nimble_port_init(void);
volatile bool bench_has_bluetooth = false;

esp_err_t
__wrap_nimble_port_init(void)
{
  return bench_has_bluetooth ? __real_nimble_port_init() : ESP_ERR_NOT_SUPPORTED;
}
