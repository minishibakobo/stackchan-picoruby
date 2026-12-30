// The RAM of a control session: the SDK's TLS settings against a server on the host, then the session's buffers.
#include <esp_eth.h>
#include <esp_eth_mac_openeth.h>
#include <esp_event.h>
#include <esp_heap_caps.h>
#include <esp_netif.h>
#include <esp_tls.h>
#include <freertos/FreeRTOS.h>
#include <freertos/event_groups.h>
#include <stdlib.h>
#include <string.h>
#include "bench.h"

#define INTERNAL (MALLOC_CAP_INTERNAL | MALLOC_CAP_8BIT)

int muse_bench_session_buffers(const size_t **sizes);

static EventGroupHandle_t got_ip;

static void
on_got_ip(void *arg, esp_event_base_t base, int32_t id, void *data)
{
  xEventGroupSetBits(got_ip, 1);
}

static bool
ethernet_up(void)
{
  if (got_ip) return true;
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
  ESP_ERROR_CHECK(esp_eth_start(handle));
  return xEventGroupWaitBits(got_ip, 1, pdFALSE, pdTRUE, pdMS_TO_TICKS(15000)) & 1;
}

static unsigned
free_ram(void)
{
  return heap_caps_get_free_size(INTERNAL);
}

void
muse_bench_session(const cJSON *request)
{
  const char *ca = cJSON_GetStringValue(cJSON_GetObjectItem(request, "ca"));
  if (!ca || !ethernet_up()) {
    say("{\"session\":null,\"why\":\"no network\"}\n");
    return;
  }
  unsigned before = free_ram();
  heap_caps_monitor_local_minimum_free_size_start();
  esp_tls_cfg_t cfg = {
    .cacert_buf = (const unsigned char *)ca,
    .cacert_bytes = strlen(ca) + 1,
    .common_name = "muse.test",
    .timeout_ms = 15000,
  };
  esp_tls_t *tls = esp_tls_init();
  int connected = esp_tls_conn_new_sync("10.0.2.2", 8, cJSON_GetNumberValue(cJSON_GetObjectItem(request, "port")), &cfg, tls);
  char reply[32] = "";
  if (connected == 1) {
    esp_tls_conn_write(tls, "ping\n", 5);
    esp_tls_conn_read(tls, reply, sizeof(reply) - 1);
  }
  unsigned least = heap_caps_get_minimum_free_size(INTERNAL);
  heap_caps_monitor_local_minimum_free_size_stop();
  unsigned after_tls = free_ram();

  const size_t *sizes;
  int count = muse_bench_session_buffers(&sizes);
  void *buffers[8] = {0};
  int got = 0;
  for (; got < count; got++) {
    buffers[got] = heap_caps_malloc(sizes[got], MALLOC_CAP_SPIRAM | MALLOC_CAP_8BIT);
    if (!buffers[got]) buffers[got] = malloc(sizes[got]);
    if (!buffers[got]) break;
  }
  say("{\"session\":{\"connected\":%s,\"before\":%u,\"handshake_least\":%u,\"after_tls\":%u,",
      connected == 1 && strcmp(reply, "pong\n") == 0 ? "true" : "false", before, least, after_tls);
  say("\"buffers\":%d,\"of\":%d,\"free\":%u,\"largest\":%u}}\n", got, count, free_ram(),
      (unsigned)heap_caps_get_largest_free_block(INTERNAL));

  // Held for the Ruby calls check.rb makes meanwhile.
  static esp_tls_t *held_tls;
  static void *held[8];
  if (held_tls) {
    esp_tls_conn_destroy(held_tls);
    for (int i = 0; i < 8; i++) free(held[i]);
  }
  held_tls = tls;
  memcpy(held, buffers, sizeof(held));
}
