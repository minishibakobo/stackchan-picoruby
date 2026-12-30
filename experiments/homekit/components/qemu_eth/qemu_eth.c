#include "qemu_eth.h"
#include <esp_eth.h>
#include <esp_eth_mac_openeth.h>
#include <esp_eth_phy.h>
#include <esp_event.h>
#include <esp_log.h>
#include <esp_netif.h>
#include <freertos/event_groups.h>

#define GOT_IP BIT0

static const char *TAG = "qemu_eth";
static EventGroupHandle_t events;
static esp_eth_handle_t eth;

static void on_got_ip(void *arg, esp_event_base_t base, int32_t id, void *data)
{
    const ip_event_got_ip_t *event = data;
    ESP_LOGI(TAG, "IP " IPSTR, IP2STR(&event->ip_info.ip));
    xEventGroupSetBits(events, GOT_IP);
}

esp_err_t qemu_eth_init(void)
{
    events = xEventGroupCreate();
    ESP_ERROR_CHECK(esp_netif_init());
    ESP_ERROR_CHECK(esp_event_loop_create_default());

    esp_netif_config_t netif_config = ESP_NETIF_DEFAULT_ETH();
    esp_netif_t *netif = esp_netif_new(&netif_config);

    eth_mac_config_t mac_config = ETH_MAC_DEFAULT_CONFIG();
    eth_phy_config_t phy_config = ETH_PHY_DEFAULT_CONFIG();
    phy_config.autonego_timeout_ms = 100;
    esp_eth_mac_t *mac = esp_eth_mac_new_openeth(&mac_config);
    esp_eth_phy_t *phy = esp_eth_phy_new_dp83848(&phy_config);
    esp_eth_config_t eth_config = ETH_DEFAULT_CONFIG(mac, phy);
    ESP_ERROR_CHECK(esp_eth_driver_install(&eth_config, &eth));
    ESP_ERROR_CHECK(esp_netif_attach(netif, esp_eth_new_netif_glue(eth)));
    return esp_event_handler_register(IP_EVENT, IP_EVENT_ETH_GOT_IP, on_got_ip, NULL);
}

esp_err_t qemu_eth_start(TickType_t ticks_to_wait)
{
    ESP_ERROR_CHECK(esp_eth_start(eth));
    return xEventGroupWaitBits(events, GOT_IP, pdFALSE, pdTRUE, ticks_to_wait) & GOT_IP ? ESP_OK : ESP_ERR_TIMEOUT;
}
