#ifndef SDU_STREAMS_H
#define SDU_STREAMS_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#define SDU_STREAMS_HEAD_BYTES 5
#define SDU_STREAMS_TOP        0x7FFFFFFFu

enum {
  SDU_DATAGRAM = 0,
  SDU_STREAM   = 1,
  SDU_LAST     = 2,
  SDU_RESET    = 3,
  SDU_STOP     = 4,
  SDU_CLOSE    = 5,
};

typedef struct {
  uint8_t kind;
  uint32_t stream, code;
  const uint8_t *bytes;
  size_t size;
} sdu_t;

#ifdef __cplusplus
extern "C" {
#endif
size_t sdu_streams_write_head(uint8_t *to, const sdu_t *sdu);
bool sdu_streams_read(const void *bytes, size_t count, sdu_t *sdu);
#ifdef __cplusplus
}
#endif
#endif
