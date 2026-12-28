idf_component_register(
  SRCS stackchan_camera_port.c
  PRIV_INCLUDE_DIRS ../../include
  PRIV_REQUIRES esp32-camera esp_timer
  WHOLE_ARCHIVE TRUE
)
