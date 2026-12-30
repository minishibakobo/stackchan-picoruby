# The QEMU test entry. build.sh adds this component only for BENCH=1 and bench builds.
set(requires espressif__cjson)
if("$ENV{MUSE_KIND}" STREQUAL "ruby")
  list(APPEND requires muse_ruby)
endif()
idf_component_register(
  SRCS bench.c session_ram.c no_radio.c
  INCLUDE_DIRS integration
  REQUIRES ${requires}
  PRIV_REQUIRES esp_driver_uart esp_wifi esp_netif esp_eth esp-tls bt esp_timer)
if("$ENV{MUSE_KIND}" STREQUAL "ruby")
  target_compile_definitions(${COMPONENT_LIB} PUBLIC MUSE_BENCH_RUBY)
endif()
foreach(function led_strip_refresh led_strip_clear esp_wifi_start nimble_port_init)
  target_link_libraries(${COMPONENT_LIB} INTERFACE "-Wl,--wrap=${function}")
endforeach()
target_link_libraries(${COMPONENT_LIB} INTERFACE "-Wl,-u,muse_bench_start")
