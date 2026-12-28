idf_component_register(
  SRCS stackchan_line.c
  PRIV_REQUIRES esp_driver_i2s esp_timer
  WHOLE_ARCHIVE TRUE
)
