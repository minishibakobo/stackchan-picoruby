# PicoRuby's VM as a component of the Muse Gadget SDK, after R2P2-ESP32's components/picoruby-esp32/CMakeLists.txt.
set(PICORUBY_DIR $ENV{R2P2}/components/picoruby-esp32/picoruby)
set(MUSE_ROOT ${COMPONENT_DIR}/../..)
set(LIBMRUBY_FILE ${PICORUBY_DIR}/build/muse-picoruby/lib/libmruby.a)
set(MRUBY_DIR ${PICORUBY_DIR}/mrbgems/picoruby-mruby/lib/mruby)

file(MAKE_DIRECTORY ${PICORUBY_DIR}/build/muse-picoruby/include ${PICORUBY_DIR}/build/prism/include)

set(PORT_SRCS "")
if(NOT CMAKE_BUILD_EARLY_EXPANSION)
  idf_component_get_property(cjson_dir espressif__cjson COMPONENT_DIR)
  set(RAKE_ENV
    MRUBY_CONFIG=${MUSE_ROOT}/build_config/muse-xtensa.rb
    CONFIG_IDF_TARGET=${IDF_TARGET}
    MUSE_CJSON_DIR=${cjson_dir}/cJSON)
  set(gem_dirs_file ${CMAKE_BINARY_DIR}/picoruby_gem_dirs.txt)
  execute_process(
    COMMAND ${CMAKE_COMMAND} -E env ${RAKE_ENV} GEM_DIRS_TARGET=muse-picoruby GEM_DIRS_OUT=${gem_dirs_file}
      rake --rakelibdir $ENV{R2P2}/components/picoruby-esp32/rakelib gem_dirs
    WORKING_DIRECTORY ${PICORUBY_DIR}
    RESULT_VARIABLE result OUTPUT_VARIABLE log ERROR_VARIABLE log)
  if(NOT result EQUAL 0)
    message(FATAL_ERROR "Failed to list the mrbgems:\n${log}")
  endif()
  file(STRINGS ${gem_dirs_file} gem_dirs)
  foreach(gem_dir ${gem_dirs})
    file(GLOB srcs CONFIGURE_DEPENDS ${gem_dir}/ports/esp32/*.c ${gem_dir}/ports/common/*.c)
    list(APPEND PORT_SRCS ${srcs})
  endforeach()
endif()

idf_component_register(
  SRCS muse_ruby.c ${PORT_SRCS}
  INCLUDE_DIRS integration ../../mrbgems/picoruby-muse-sdk/include
  PRIV_INCLUDE_DIRS
    $ENV{MUSE_SDK}/esp32/main
    ${PICORUBY_DIR}/include
    ${PICORUBY_DIR}/mrbgems/picoruby-machine/include
    ${PICORUBY_DIR}/mrbgems/mruby-compiler/include
    ${PICORUBY_DIR}/mrbgems/mruby-compiler/vendor/prism/include
    ${PICORUBY_DIR}/build/prism/include
    ${PICORUBY_DIR}/build/muse-picoruby/include
    ${MRUBY_DIR}/include
    ${MRUBY_DIR}/mrbgems/mruby-task/include
  REQUIRES espressif__cjson
  PRIV_REQUIRES esp_driver_gpio esp_driver_uart esp_driver_usb_serial_jtag esp_timer esp_hw_support esp_adc)

target_compile_definitions(${COMPONENT_LIB} PRIVATE
  MRB_TICK_UNIT=10 MRB_TIMESLICE_TICK_COUNT=1 MRBC_CONVERT_CRLF=1 MRB_UTF8_STRING
  MRB_INT32=1 MRB_WORD_BOXING=1 MRB_32BIT=1 PICORB_ALLOC_ESTALLOC PICORB_ALLOC_ALIGN=8
  PICORB_VM_MRUBY MRB_USE_TASK_SCHEDULER PICORB_PLATFORM_ESP32 NDEBUG)

# ESP-IDF 6 makes warnings errors, and picoruby-gpio compares a uint8_t with 0.
target_compile_options(${COMPONENT_LIB} PRIVATE -Wno-error=type-limits)

file(GLOB_RECURSE gem_files CONFIGURE_DEPENDS ${MUSE_ROOT}/mrbgems/*)
add_custom_command(
  OUTPUT ${LIBMRUBY_FILE}
  COMMAND ${CMAKE_COMMAND} -E env ${RAKE_ENV} rake
  DEPENDS ${MUSE_ROOT}/build_config/muse-xtensa.rb ${gem_files}
  WORKING_DIRECTORY ${PICORUBY_DIR}
  COMMENT "PicoRuby build"
  VERBATIM)
add_custom_target(muse_picoruby DEPENDS ${LIBMRUBY_FILE})
add_dependencies(${COMPONENT_LIB} muse_picoruby)
add_prebuilt_library(muse_libmruby ${LIBMRUBY_FILE} REQUIRES ${COMPONENT_NAME})
target_link_libraries(${COMPONENT_LIB} PRIVATE muse_libmruby)
# Nothing calls muse_ruby.c: its constructor starts the VM.
target_link_libraries(${COMPONENT_LIB} INTERFACE "-Wl,-u,muse_ruby_start")

set(app_c ${CMAKE_CURRENT_BINARY_DIR}/muse_ruby_app.c)
add_custom_command(
  OUTPUT ${app_c}
  COMMAND ${PICORUBY_DIR}/bin/mrbc -Bmuse_ruby_app -o${app_c} $ENV{MUSE_APP}
  DEPENDS $ENV{MUSE_APP}
  VERBATIM)
target_sources(${COMPONENT_LIB} PRIVATE ${app_c})
