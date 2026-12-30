cmake_minimum_required(VERSION 3.16)

set(EXTRA_COMPONENT_DIRS
  $ENV{R2P2}/components
  ${CMAKE_CURRENT_LIST_DIR}/../components/qemu_eth)
if(NOT DEFINED ENV{WITHOUT_HOMEKIT})
  list(APPEND EXTRA_COMPONENT_DIRS $ENV{HOMEKIT_SDK}/components/homekit)
endif()

include($ENV{IDF_PATH}/tools/cmake/project.cmake)
if(DEFINED ENV{WITHOUT_HOMEKIT})
  idf_build_set_property(DEPENDENCIES_LOCK "${CMAKE_BINARY_DIR}/dependencies.lock")
endif()
project(picoruby-homekit)

if(NOT DEFINED ENV{WITHOUT_HOMEKIT})
  idf_component_get_property(picoruby_lib picoruby-esp32 COMPONENT_LIB)
  target_link_libraries(${picoruby_lib} PRIVATE idf::esp_hap_core idf::esp_hap_apple_profiles)
  target_compile_definitions(${picoruby_lib} PRIVATE HOMEKIT_TRANSPORT=HAP_TRANSPORT_ETHERNET)
endif()
