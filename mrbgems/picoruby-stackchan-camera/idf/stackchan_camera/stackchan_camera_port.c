#include <string.h>

#include "freertos/FreeRTOS.h"
#include "freertos/task.h"
#include "freertos/idf_additions.h"
#include "esp_camera.h"
#include "esp_heap_caps.h"
#include "esp_timer.h"

#include "stackchan_camera_port.h"

#define CAMERA_CORE        1
#define CAMERA_STACK_BYTES 16384
#define SYSTEM_I2C_PORT    0

typedef struct {
  uint8_t *out;
  size_t room;
  size_t size;
} album_t;

static void (*camera_job)(void) = NULL;

const char *
stackchan_camera_port_init(void)
{
  const camera_config_t config = {
    .pin_pwdn = -1,
    .pin_reset = -1,
    .pin_xclk = -1,
    .pin_sccb_sda = -1,
    .pin_sccb_scl = -1,
    .pin_d0 = 39,
    .pin_d1 = 40,
    .pin_d2 = 41,
    .pin_d3 = 42,
    .pin_d4 = 15,
    .pin_d5 = 16,
    .pin_d6 = 48,
    .pin_d7 = 47,
    .pin_vsync = 46,
    .pin_href = 38,
    .pin_pclk = 45,
    .xclk_freq_hz = 20000000,
    .pixel_format = PIXFORMAT_YUV422,
    .frame_size = FRAMESIZE_QVGA,
    .fb_count = 1,
    .fb_location = CAMERA_FB_IN_PSRAM,
    .grab_mode = CAMERA_GRAB_WHEN_EMPTY,
    .sccb_i2c_port = SYSTEM_I2C_PORT,
  };
  const esp_err_t failure = esp_camera_init(&config);
  return failure == ESP_OK ? NULL : esp_err_to_name(failure);
}

void
stackchan_camera_port_deinit(void)
{
  esp_camera_deinit();
}

bool
stackchan_camera_port_take(stackchan_camera_frame_t *frame)
{
  camera_fb_t *picture = esp_camera_fb_get();
  if (picture == NULL) return false;
  frame->data = picture->buf;
  frame->size = picture->len;
  frame->handle = picture;
  return true;
}

void
stackchan_camera_port_return(stackchan_camera_frame_t *frame)
{
  esp_camera_fb_return(frame->handle);
}

static size_t
keep(void *arg, size_t index, const void *data, size_t len)
{
  album_t *album = arg;
  if (index < album->room) {
    const size_t left = album->room - index;
    memcpy(album->out + index, data, len < left ? len : left);
  }
  album->size = index + len;
  return len;
}

size_t
stackchan_camera_port_encode(const stackchan_camera_frame_t *frame, int quality, uint8_t *out, size_t room)
{
  album_t album = { .out = out, .room = room, .size = 0 };
  return frame2jpg_cb(frame->handle, (uint8_t)quality, keep, &album) ? album.size : 0;
}

void *
stackchan_camera_port_alloc(size_t bytes)
{
  return heap_caps_calloc(1, bytes, MALLOC_CAP_SPIRAM | MALLOC_CAP_8BIT);
}

static void
camera_main(void *arg)
{
  (void)arg;
  camera_job();
}

bool
stackchan_camera_port_spawn(void (*job)(void))
{
  camera_job = job;
  return xTaskCreatePinnedToCoreWithCaps(camera_main, "camera", CAMERA_STACK_BYTES, NULL, tskIDLE_PRIORITY + 1, NULL,
                                         CAMERA_CORE, MALLOC_CAP_SPIRAM | MALLOC_CAP_8BIT) == pdPASS;
}

void
stackchan_camera_port_sleep_ms(int ms)
{
  vTaskDelay(pdMS_TO_TICKS(ms) + 1);
}

int64_t
stackchan_camera_port_now_us(void)
{
  return esp_timer_get_time();
}

int
stackchan_camera_port_stack_free(void)
{
  return (int)uxTaskGetStackHighWaterMark(NULL);
}

void
stackchan_camera_port_memory(int *internal_free, int *internal_least)
{
  *internal_free = (int)heap_caps_get_free_size(MALLOC_CAP_INTERNAL | MALLOC_CAP_8BIT);
  *internal_least = (int)heap_caps_get_minimum_free_size(MALLOC_CAP_INTERNAL | MALLOC_CAP_8BIT);
}
