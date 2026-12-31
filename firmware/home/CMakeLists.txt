# The firmware with both modes: the robot of R2P2-ESP32 (iPhone mode) and the Muse Gadget SDK with HomeKit (home mode).
# tools/device.rb builds it when HOME_MODE=1. The app_main() that picks the mode is stackchan_home.c.
cmake_minimum_required(VERSION 3.16)

set(EXTRA_COMPONENT_DIRS $ENV{R2P2}/components $ENV{R2P2_EXTRA_COMPONENT_DIRS} $ENV{HOMEKIT_SDK}/components/homekit)
if(DEFINED ENV{HOME_BENCH})
  list(APPEND EXTRA_COMPONENT_DIRS $ENV{STACKCHAN_ROOT}/bench/home/stackchan_home_bench)
endif()
set(PRODUCT_CONTROL_COMPONENT stackchan_home)
set(PRODUCT_CONTROL_EXTENSION_HEADER muse_ruby.h)
set(PRODUCT_CONTROL_EXTENSION_IMPL muse_ruby.inc)

include($ENV{MUSE_SDK}/esp32/cmake/project.cmake)
project(stackchan-home)
include($ENV{MUSE_SDK}/esp32/cmake/validate_config.cmake)

idf_component_get_property(muse_sdk main COMPONENT_LIB)
target_compile_definitions(${muse_sdk} PRIVATE app_main=muse_app_main)

idf_component_get_property(picoruby picoruby-esp32 COMPONENT_LIB)
target_link_libraries(${picoruby} PRIVATE idf::main idf::espressif__cjson idf::esp_hap_core idf::esp_hap_apple_profiles)
target_compile_options(${picoruby} PRIVATE -Wno-error=type-limits)
if(DEFINED ENV{HOME_BENCH})
  target_compile_definitions(${picoruby} PRIVATE HOMEKIT_TRANSPORT=HAP_TRANSPORT_ETHERNET)
endif()
