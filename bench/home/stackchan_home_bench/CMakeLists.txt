idf_component_register(
  SRCS bench.c session.c network.c no_radio.c
  PRIV_INCLUDE_DIRS $ENV{STACKCHAN_ROOT}/mrbgems/picoruby-stackchan-home/include $ENV{MUSE_SDK}/esp32/components/muse_restart/include
  PRIV_REQUIRES esp_driver_uart esp_wifi esp_netif esp_eth esp_event esp-tls bt esp_timer espressif__cjson
  WHOLE_ARCHIVE TRUE
)
foreach(function esp_wifi_start nimble_port_init)
  target_link_libraries(${COMPONENT_LIB} INTERFACE "-Wl,--wrap=${function}")
endforeach()
