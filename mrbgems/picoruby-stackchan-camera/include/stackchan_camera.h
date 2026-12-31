#ifndef STACKCHAN_CAMERA_H
#define STACKCHAN_CAMERA_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#define STACKCHAN_CAMERA_WIDTH        320
#define STACKCHAN_CAMERA_HEIGHT       240
#define STACKCHAN_CAMERA_FRAME_BYTES  (STACKCHAN_CAMERA_WIDTH * STACKCHAN_CAMERA_HEIGHT * 2)
#define STACKCHAN_CAMERA_THUMB_WIDTH  40
#define STACKCHAN_CAMERA_THUMB_HEIGHT 30
#define STACKCHAN_CAMERA_THUMB_BYTES  (STACKCHAN_CAMERA_THUMB_WIDTH * STACKCHAN_CAMERA_THUMB_HEIGHT)
#define STACKCHAN_CAMERA_LIVE_WIDTH   160
#define STACKCHAN_CAMERA_LIVE_HEIGHT  120
#define STACKCHAN_CAMERA_LIVE_BYTES   (STACKCHAN_CAMERA_LIVE_WIDTH * STACKCHAN_CAMERA_LIVE_HEIGHT * 2)
#define STACKCHAN_CAMERA_JPEG_BYTES   65536
#define STACKCHAN_CAMERA_INTERVAL_MS  200
#define STACKCHAN_CAMERA_IDLE_MS      50

typedef enum {
  STACKCHAN_CAMERA_OFF,
  STACKCHAN_CAMERA_STARTING,
  STACKCHAN_CAMERA_ON,
  STACKCHAN_CAMERA_SHOOTING,
  STACKCHAN_CAMERA_STOPPING,
  STACKCHAN_CAMERA_FAILED
} stackchan_camera_state_t;

#ifdef __cplusplus
extern "C" {
#endif
bool stackchan_camera_start(int interval_ms);
stackchan_camera_state_t stackchan_camera_state(void);
const char *stackchan_camera_state_name(void);
void stackchan_camera_stop(void);
const uint8_t *stackchan_camera_thumbnail(void);
bool stackchan_camera_shoot(int quality);
size_t stackchan_camera_jpeg_size(void);
size_t stackchan_camera_jpeg_part(size_t at, size_t size, const uint8_t **part);
const char *stackchan_camera_report(void);
#ifdef __cplusplus
}
#endif
#endif
