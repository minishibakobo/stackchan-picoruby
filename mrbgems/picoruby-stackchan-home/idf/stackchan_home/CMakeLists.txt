set(MUSE_GEM $ENV{HOME_GEMS}/picoruby-muse)
idf_component_register(
  SRCS stackchan_home.c stackchan_muse_voice.c
  INCLUDE_DIRS ${MUSE_GEM}/example/components/muse_ruby/integration ${MUSE_GEM}/include
  PRIV_INCLUDE_DIRS ../../include $ENV{MUSE_SDK}/esp32/main $ENV{MUSE_SDK}/esp32/components/muse
  REQUIRES espressif__cjson
  PRIV_REQUIRES picoruby-esp32 nvs_flash esp_netif bt
  LDFRAGMENTS linker.lf
  WHOLE_ARCHIVE TRUE
)
littlefs_create_partition_image(storage $ENV{R2P2}/storage FLASH_IN_PROJECT)
