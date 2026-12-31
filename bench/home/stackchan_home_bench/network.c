#include "bench.h"

#include <esp_eth.h>
#include <esp_eth_mac_openeth.h>
#include <esp_event.h>
#include <esp_netif.h>
#include <freertos/FreeRTOS.h>
#include <freertos/event_groups.h>

static EventGroupHandle_t got_ip;

static void
on_got_ip(void *arg, esp_event_base_t base, int32_t id, void *data)
{
  xEventGroupSetBits(got_ip, 1);
}

bool
bench_network_up(int *took)
{
  static int driver;
  if (!got_ip) {
    size_t before = heap_caps_get_free_size(INTERNAL);
    got_ip = xEventGroupCreate();
    esp_netif_config_t netif_config = ESP_NETIF_DEFAULT_ETH();
    esp_netif_t *netif = esp_netif_new(&netif_config);
    eth_mac_config_t mac_config = ETH_MAC_DEFAULT_CONFIG();
    eth_phy_config_t phy_config = ETH_PHY_DEFAULT_CONFIG();
    phy_config.autonego_timeout_ms = 100;
    esp_eth_config_t config = ETH_DEFAULT_CONFIG(esp_eth_mac_new_openeth(&mac_config), esp_eth_phy_new_generic(&phy_config));
    esp_eth_handle_t handle;
    ESP_ERROR_CHECK(esp_eth_driver_install(&config, &handle));
    ESP_ERROR_CHECK(esp_netif_attach(netif, esp_eth_new_netif_glue(handle)));
    ESP_ERROR_CHECK(esp_event_handler_register(IP_EVENT, IP_EVENT_ETH_GOT_IP, on_got_ip, NULL));
    driver = before - heap_caps_get_free_size(INTERNAL);
    ESP_ERROR_CHECK(esp_eth_start(handle));
  }
  *took = driver;
  return xEventGroupWaitBits(got_ip, 1, pdFALSE, pdTRUE, pdMS_TO_TICKS(15000)) & 1;
}
