#pragma once
#include <esp_err.h>
#include <freertos/FreeRTOS.h>

esp_err_t qemu_eth_init(void);
esp_err_t qemu_eth_start(TickType_t ticks_to_wait);
void heap_report_start(void);
