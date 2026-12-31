#include <heap_report.h>
#include <picoruby-esp32.h>
#ifdef BOARD_WIFI
#include <board_wifi.h>
#else
#include <qemu_eth.h>
#endif

#ifdef WIFI_RAM
#include <esp_heap_caps.h>
#include <esp_wifi.h>
#include <nvs_flash.h>
#include <stdio.h>

static void take_wifi_ram(void)
{
    const uint32_t internal = MALLOC_CAP_INTERNAL | MALLOC_CAP_8BIT;
    size_t before = heap_caps_get_free_size(internal);
    wifi_init_config_t config = WIFI_INIT_CONFIG_DEFAULT();
    ESP_ERROR_CHECK(nvs_flash_init());
    ESP_ERROR_CHECK(esp_wifi_init(&config));
    printf("[WIFI] esp_wifi_init took %u\n", (unsigned)(before - heap_caps_get_free_size(internal)));
}
#endif

void app_main(void)
{
    heap_report_start();
#ifdef BOARD_WIFI
    board_wifi_start(pdMS_TO_TICKS(30000));
#else
    ESP_ERROR_CHECK(qemu_eth_init());
    ESP_ERROR_CHECK(qemu_eth_start(pdMS_TO_TICKS(30000)));
#endif
#ifdef WIFI_RAM
    take_wifi_ram();
#endif
    picoruby_esp32();
}
