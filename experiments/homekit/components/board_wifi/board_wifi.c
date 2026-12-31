#include "board_wifi.h"
#include <driver/usb_serial_jtag.h>
#include <esp_event.h>
#include <esp_log.h>
#include <esp_netif.h>
#include <esp_wifi.h>
#include <freertos/event_groups.h>
#include <nvs_flash.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define GOT_IP BIT0
#define MAX_SEEN 20
#define ASK_SECONDS 15

static EventGroupHandle_t events;
static volatile bool joining;

static void on_event(void *arg, esp_event_base_t base, int32_t id, void *data)
{
    if (base == IP_EVENT) {
        xEventGroupSetBits(events, GOT_IP);
        return;
    }
    xEventGroupClearBits(events, GOT_IP);
    printf("[WIFI] left reason=%d\n", ((wifi_event_sta_disconnected_t *)data)->reason);
    if (joining) {
        esp_wifi_connect();
    }
}

static void print_networks(void)
{
    uint16_t count = MAX_SEEN;
    wifi_ap_record_t *seen = calloc(count, sizeof(*seen));
    if (!seen || esp_wifi_scan_start(NULL, true) != ESP_OK || esp_wifi_scan_get_ap_records(&count, seen) != ESP_OK) {
        count = 0;
    }
    for (int i = 0; i < count; i++) {
        printf("[SCAN] ");
        for (const uint8_t *c = seen[i].ssid; *c; c++) {
            printf("%02x", *c);
        }
        printf(" %d\n", seen[i].rssi);
    }
    printf("[SCAN] end\n");
    free(seen);
}

static bool read_line(char *line, size_t size)
{
    size_t used = 0;
    while (used < size - 1) {
        if (usb_serial_jtag_read_bytes(line + used, 1, pdMS_TO_TICKS(ASK_SECONDS * 1000)) == 0) {
            return false;
        }
        if (line[used] == '\n') {
            break;
        }
        used++;
    }
    line[used] = 0;
    return true;
}

static bool from_hex(const char *hex, uint8_t *bytes, size_t size)
{
    size_t length = strlen(hex) / 2;
    if (length > size) {
        return false;
    }
    for (size_t i = 0; i < length; i++) {
        unsigned value;
        if (sscanf(hex + i * 2, "%2x", &value) != 1) {
            return false;
        }
        bytes[i] = value;
    }
    return true;
}

static bool ask_for_network(wifi_config_t *config)
{
    static char line[256];
    usb_serial_jtag_driver_config_t usb = { .rx_buffer_size = 512, .tx_buffer_size = 256 };
    ESP_ERROR_CHECK(usb_serial_jtag_driver_install(&usb));
    printf("[WIFI] waiting for a network\n");
    bool done = false;
    while (!done && read_line(line, sizeof(line))) {
        if (strcmp(line, "SCAN") == 0) {
            print_networks();
            continue;
        }
        char *save;
        char *word = strtok_r(line, " ", &save);
        char *name = strtok_r(NULL, " ", &save);
        char *secret = strtok_r(NULL, " ", &save);
        if (word && name && strcmp(word, "JOIN") == 0) {
            memset(config, 0, sizeof(*config));
            done = from_hex(name, config->sta.ssid, sizeof(config->sta.ssid)) &&
                   (!secret || from_hex(secret, config->sta.password, sizeof(config->sta.password)));
        }
        printf(done ? "[WIFI] got a network\n" : "[WIFI] not understood\n");
    }
    memset(line, 0, sizeof(line));
    ESP_ERROR_CHECK(usb_serial_jtag_driver_uninstall());
    return done;
}

void board_wifi_start(TickType_t ticks_to_wait)
{
    esp_log_level_set("wifi", ESP_LOG_ERROR);
    esp_log_level_set("esp_netif_handlers", ESP_LOG_WARN);
    events = xEventGroupCreate();
    ESP_ERROR_CHECK(nvs_flash_init());
    ESP_ERROR_CHECK(esp_netif_init());
    ESP_ERROR_CHECK(esp_event_loop_create_default());
    esp_netif_create_default_wifi_sta();
    wifi_init_config_t init = WIFI_INIT_CONFIG_DEFAULT();
    ESP_ERROR_CHECK(esp_wifi_init(&init));
    ESP_ERROR_CHECK(esp_event_handler_register(WIFI_EVENT, WIFI_EVENT_STA_DISCONNECTED, on_event, NULL));
    ESP_ERROR_CHECK(esp_event_handler_register(IP_EVENT, IP_EVENT_STA_GOT_IP, on_event, NULL));
    ESP_ERROR_CHECK(esp_wifi_set_mode(WIFI_MODE_STA));

    wifi_config_t config;
    ESP_ERROR_CHECK(esp_wifi_get_config(WIFI_IF_STA, &config));
    ESP_ERROR_CHECK(esp_wifi_start());
    ESP_ERROR_CHECK(esp_wifi_set_ps(WIFI_PS_NONE));
    bool fresh = config.sta.ssid[0] == 0;
    if (fresh) {
        if (!ask_for_network(&config)) {
            printf("[WIFI] no network\n");
            return;
        }
        ESP_ERROR_CHECK(esp_wifi_set_config(WIFI_IF_STA, &config));
    }
    memset(&config, 0, sizeof(config));

    joining = true;
    esp_wifi_connect();
    bool joined = xEventGroupWaitBits(events, GOT_IP, pdFALSE, pdTRUE, ticks_to_wait) & GOT_IP;
    if (fresh && !joined) {
        printf("[WIFI] could not join, forgetting the network\n");
        joining = false;
        ESP_ERROR_CHECK(esp_wifi_restore());
        esp_restart();
    }
    printf(joined ? "[WIFI] joined\n" : "[WIFI] still trying\n");
}
