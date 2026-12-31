idf_component_register(SRCS board_wifi.c
                       INCLUDE_DIRS .
                       PRIV_REQUIRES esp_wifi esp_netif esp_event nvs_flash esp_driver_usb_serial_jtag)
