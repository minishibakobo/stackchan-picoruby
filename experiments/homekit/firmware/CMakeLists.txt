cmake_minimum_required(VERSION 3.16)

set(EXTRA_COMPONENT_DIRS
  $ENV{R2P2}/components
  ${CMAKE_CURRENT_LIST_DIR}/../components/heap_report)
if(DEFINED ENV{BOARD_WIFI})
  list(APPEND EXTRA_COMPONENT_DIRS ${CMAKE_CURRENT_LIST_DIR}/../components/board_wifi)
else()
  list(APPEND EXTRA_COMPONENT_DIRS ${CMAKE_CURRENT_LIST_DIR}/../components/qemu_eth)
endif()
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
  if(NOT DEFINED ENV{BOARD_WIFI})
    target_compile_definitions(${picoruby_lib} PRIVATE HOMEKIT_TRANSPORT=HAP_TRANSPORT_ETHERNET)
  endif()
endif()
