idf_component_register(SRCS qemu_eth.c heap_report.c
                       INCLUDE_DIRS .
                       PRIV_REQUIRES esp_eth esp_netif esp_event esp_driver_uart)
