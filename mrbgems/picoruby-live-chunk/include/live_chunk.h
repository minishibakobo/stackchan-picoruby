#ifndef LIVE_CHUNK_H
#define LIVE_CHUNK_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#define LIVE_CHUNK_SOUND      1
#define LIVE_CHUNK_PICTURE    2
#define LIVE_CHUNK_KINDS      2
#define LIVE_CHUNK_HEAD_BYTES 16
#define LIVE_CHUNK_TOP        0x7FFFFFFFu

typedef struct {
  uint8_t kind;
  uint32_t number, time_ms, size;
} live_chunk_t;

typedef struct {
  uint8_t *room;
  size_t longest, have;
  live_chunk_t chunk;
  uint32_t last[LIVE_CHUNK_KINDS], missing[LIVE_CHUNK_KINDS], late[LIVE_CHUNK_KINDS], skipped;
  bool begun[LIVE_CHUNK_KINDS], whole;
} live_chunk_reader_t;

#ifdef __cplusplus
extern "C" {
#endif
void live_chunk_write(uint8_t *head, const live_chunk_t *chunk);
bool live_chunk_read(const uint8_t *head, live_chunk_t *chunk);
int32_t live_chunk_apart(uint32_t later, uint32_t earlier);

void live_chunk_open(live_chunk_reader_t *reader, void *room, size_t bytes);
size_t live_chunk_feed(live_chunk_reader_t *reader, const void *bytes, size_t count);
const uint8_t *live_chunk_body(const live_chunk_reader_t *reader);
#ifdef __cplusplus
}
#endif
#endif
