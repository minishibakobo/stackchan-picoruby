idf_component_register(SRCS app_wifi.c
                       INCLUDE_DIRS .
                       PRIV_REQUIRES esp_hap_core qemu_eth heap_report nvs_flash)
target_link_libraries(${COMPONENT_LIB} INTERFACE "-Wl,--wrap=hap_init" "-Wl,--wrap=iot_button_new_gpio_device")
