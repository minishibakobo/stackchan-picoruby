#include "app_wifi.h"
#include <hap.h>
#include <heap_report.h>
#include <qemu_eth.h>

int __real_hap_init(hap_transport_t transport);

int __wrap_hap_init(hap_transport_t transport)
{
    return __real_hap_init(HAP_TRANSPORT_ETHERNET);
}

esp_err_t __wrap_iot_button_new_gpio_device(const void *button, const void *gpio, void **handle)
{
    return ESP_ERR_NOT_SUPPORTED;
}

void app_wifi_init(void)
{
    ESP_ERROR_CHECK(qemu_eth_init());
}

esp_err_t app_wifi_start(TickType_t ticks_to_wait)
{
    esp_err_t err = qemu_eth_start(ticks_to_wait);
    heap_report_start();
    return err;
}
