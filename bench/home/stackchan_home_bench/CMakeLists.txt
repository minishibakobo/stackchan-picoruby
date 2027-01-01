idf_component_register(
  SRCS bench.c session.c network.c no_radio.c low.c tunnel.c call.c line.c
  PRIV_INCLUDE_DIRS $ENV{STACKCHAN_ROOT}/mrbgems/picoruby-stackchan-home/include $ENV{STACKCHAN_ROOT}/mrbgems/picoruby-stackchan-sound/include $ENV{MUSE_SDK}/esp32/components/muse $ENV{MUSE_SDK}/esp32/components/muse_restart/include $ENV{MUSE_SDK}/esp32/main
  PRIV_REQUIRES lwip esp_driver_uart esp_wifi esp_netif esp_eth esp_event esp-tls bt esp_timer espressif__cjson picoruby-esp32 esp_driver_i2s
  WHOLE_ARCHIVE TRUE
)
foreach(function esp_wifi_start nimble_port_init stackchan_call_port_ready stackchan_call_port_begin stackchan_call_port_end
    stackchan_call_port_event stackchan_call_port_read stackchan_call_port_send i2s_channel_register_event_callback aec_process)
  target_link_libraries(${COMPONENT_LIB} INTERFACE "-Wl,--wrap=${function}")
endforeach()
