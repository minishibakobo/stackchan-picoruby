#ifndef STACKCHAN_CAMERA_PORT_H
#define STACKCHAN_CAMERA_PORT_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

typedef struct {
  const uint8_t *data;
  size_t size;
  void *handle;
} stackchan_camera_frame_t;

#ifdef __cplusplus
extern "C" {
#endif
const char *stackchan_camera_port_init(void);
bool stackchan_camera_port_take(stackchan_camera_frame_t *frame);
void stackchan_camera_port_return(stackchan_camera_frame_t *frame);
size_t stackchan_camera_port_encode(const stackchan_camera_frame_t *frame, int quality, uint8_t *out, size_t room);
void stackchan_camera_port_deinit(void);
void *stackchan_camera_port_alloc(size_t bytes);
bool stackchan_camera_port_spawn(void (*task)(void));
void stackchan_camera_port_sleep_ms(int ms);
int64_t stackchan_camera_port_now_us(void);
int stackchan_camera_port_stack_free(void);
void stackchan_camera_port_memory(int *internal_free, int *internal_least);
#ifdef __cplusplus
}
#endif
#endif
