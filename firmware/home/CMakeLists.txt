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

# Each setup and each reset of the gadget erases every data partition and NVS entry that the SDK does not know. The robot's app and mode stay.
file(READ $ENV{MUSE_SDK}/esp32/components/muse/muse_owner_keys.h owner_keys)
foreach(kept "MUSE_KEEP_PARTITIONS \"storage\"," "MUSE_KEEP_KEYS {\"stackchan\", \"home\"},")
  string(REGEX REPLACE " .*" "" list ${kept})
  string(REPLACE "#define ${list} " "#define ${kept} " with_ours "${owner_keys}")
  if(with_ours STREQUAL owner_keys)
    message(FATAL_ERROR "muse_owner_keys.h of the Muse Gadget SDK has no ${list}")
  endif()
  set(owner_keys "${with_ours}")
endforeach()
file(WRITE ${CMAKE_BINARY_DIR}/kept/muse_owner_keys.h "${owner_keys}")
target_include_directories(${muse_sdk} BEFORE PRIVATE ${CMAKE_BINARY_DIR}/kept)

idf_component_get_property(picoruby picoruby-esp32 COMPONENT_LIB)
target_link_libraries(${picoruby} PRIVATE idf::main idf::espressif__cjson idf::esp_hap_core idf::esp_hap_apple_profiles)
target_compile_options(${picoruby} PRIVATE -Wno-error=type-limits)
if(DEFINED ENV{HOME_BENCH})
  target_compile_definitions(${picoruby} PRIVATE HOMEKIT_TRANSPORT=HAP_TRANSPORT_ETHERNET)
endif()
