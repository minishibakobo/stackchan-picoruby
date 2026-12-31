#include "../include/sdu_streams.h"

#define NUMBER_BYTES 4

static size_t
put(uint8_t *to, uint32_t value)
{
  for (int i = NUMBER_BYTES; i-- > 0; value >>= 8) to[i] = (uint8_t)value;
  return NUMBER_BYTES;
}

static uint32_t
get(const uint8_t *from)
{
  uint32_t value = 0;
  for (int i = 0; i < NUMBER_BYTES; i++) value = value << 8 | from[i];
  return value;
}

static bool
has_stream(uint8_t kind)
{
  return kind >= SDU_STREAM && kind <= SDU_STOP;
}

static bool
has_code(uint8_t kind)
{
  return kind >= SDU_RESET && kind <= SDU_CLOSE;
}

size_t
sdu_streams_write_head(uint8_t *to, const sdu_t *sdu)
{
  size_t used = 1;
  to[0] = sdu->kind;
  if (has_stream(sdu->kind)) used += put(to + used, sdu->stream);
  if (has_code(sdu->kind)) used += put(to + used, sdu->code);
  return used;
}

bool
sdu_streams_read(const void *bytes, size_t count, sdu_t *sdu)
{
  const uint8_t *from = bytes;
  *sdu = (sdu_t){0};
  if (!count || from[0] > SDU_CLOSE) return false;
  sdu->kind = from[0];
  const size_t used = 1 + (has_stream(sdu->kind) ? NUMBER_BYTES : 0) + (has_code(sdu->kind) ? NUMBER_BYTES : 0);
  if (count < used || (has_code(sdu->kind) && count > used)) return false;
  if (has_stream(sdu->kind)) sdu->stream = get(from + 1);
  if (has_code(sdu->kind)) sdu->code = get(from + used - NUMBER_BYTES);
  sdu->bytes = from + used;
  sdu->size = count - used;
  return sdu->stream <= SDU_STREAMS_TOP && sdu->code <= SDU_STREAMS_TOP;
}

#if defined(PICORB_VM_MRUBY)
#include "mruby/sdu_streams.c"
#endif
