cmake_minimum_required(VERSION 3.16)

set(SDK $ENV{HOMEKIT_SDK})
set(EXTRA_COMPONENT_DIRS
  ${SDK}/components/homekit
  ${SDK}/examples/common/app_hap_setup_payload
  ${SDK}/examples/lightbulb/main
  ${CMAKE_CURRENT_LIST_DIR}/../components/qemu_eth
  ${CMAKE_CURRENT_LIST_DIR}/../components/heap_report
  ${CMAKE_CURRENT_LIST_DIR}/../components/app_wifi)

include($ENV{IDF_PATH}/tools/cmake/project.cmake)
project(lightbulb)
